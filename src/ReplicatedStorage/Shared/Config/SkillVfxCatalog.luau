--!strict
-- ReplicatedStorage/Shared/Config/SkillVfxCatalog.luau
-- How each hero's attacks look (docs/projectile-skill-vfx-plan.md, section 6). Pure data, read by
-- CombatVfx/SkillVfx on the client. Cosmetic only: damage, targets and timing come from the
-- server's HERO_CUE. Lookup order: Heroes[heroId] -> Weapons[weaponType].
--
-- Each tier names a Style, the SkillVfx player that draws it:
--   Basic    SHOT (bow arrow), BOLT (caster projectile), SLASH (melee arc on the target)
--   Special  VOLLEY (bow), CLEAVE (Vanguard cone), CROSS (Striker), TREMOR (Berserker),
--            CHAIN (Scholar), MEND (Healer), PLUNGE (two falling stabs; Han),
--            BEAM (an instant straight laser from the attacker through the target; Vane),
--            PIERCER (one heavy bolt that punches through and leaves a fading ribbon; Astrea),
--            WHIRL (crescents sweeping a full circle round the attacker, one per damage tick; Rhyman),
--            REFRACTION (a prism from the staff tip that breaks on the target and splits into
--            shards flying on to the enemies the hit carried to, up to Bounces; Seraphine),
--            TWIN_WICKS (two lantern flames curl in on the target, then a mote flies from the
--            healer to each ally the server healed; Liora)
--   Skill    STORM (bow), BULWARK (Vanguard), TEMPEST (Striker), CRYSTALS (Berserker),
--            PILLAR (Scholar), SANCTUARY (Healer), WAKE (a dash streak and a lingering circle of
--            slashes, one wave per damage tick; Han), SINGULARITY (a black hole on the aim point
--            that pulses on every damage tick and collapses on the last; Vane),
--            CONSTELLATION (a constellation draws itself over the aim point, then its stars
--            fall as bolts, one wave per damage tick; Astrea), EXECUTE (one tall vertical cut
--            through the target, a blade of light from above and a fissure past it; Rhyman),
--            HALL_OF_MIRRORS (Spikes mirror crystals rise round the target and beam into it and
--            every enemy inside on each damage tick, then shatter; Seraphine),
--            ROAD_HOME (a lantern raised over the healer, a column and sigil on her and a shaft
--            of light on every squad hero; the Waystone lanterns come from the server's
--            WAYSTONE messages, SkillVfx.PlayWaystone; Liora),
--            THUNDERHEAD (a copper storm ring overhead and one thunderbolt per damage tick rolling
--            across the zone; Orin), STARFALL (a star-chart turning overhead drops a blazing
--            star-shard on the aim point, which leaves starfire on the ground; Wren)
-- Any tier may carry Sound: the hero's own cues for that attack (SkillVfx plays it instead of the
-- style's): Cast at release, Impact on arrival, Extra cues, Charge at the wind-up.
-- The other fields are that style's knobs; a style ignores the ones it does not use.
-- A hero's attack clip may carry a Charge marker (HeroClips) before Release; at it SkillVfx
-- plays the style's wind-up, if it has one (BOLT: a glyph in the casting hand, Origin LEFT_HAND;
-- BEAM: energy gathering on the staff tip; SINGULARITY: the floor dimming and drawing inward;
-- PIERCER: starlight drawn into the nocked arrow; CONSTELLATION: crescents of light round the
-- spinning archer; WHIRL: dust drawn in round his feet; EXECUTE: the target marked from above).

export type Palette = {
	Primary: Color3, -- trail, glow and main strokes
	Secondary: Color3, -- rings, sigils, accents
	Core: Color3, -- bright centre of bursts
	Accent: Color3?, -- optional fourth colour: small highlights (Vane's gold), or what a nebula cools to (Astrea)
}

export type SoundCue = {
	Key: string, -- SoundCatalog cue
	DelayFromStart: number?,
	AtTarget: boolean?,
	Pitch: number?,
	VolumeScale: number?,
}

export type SoundSpec = {
	Cast: string?, -- SoundCatalog cue played at release (from the hero)
	CastPitch: number?,
	CastVolume: number?,
	Impact: string?, -- played at the server impact time (at the target)
	ImpactPitch: number?,
	ImpactVolume: number?,
	Extra: { SoundCue }?,
	Charge: string?, -- the wind-up cue at the clip's Charge marker
}

export type TierRecipe = {
	Style: string,
	Sound: SoundSpec?, -- the hero's own cues for this tier (see the header)
	Projectile: string?, -- ProjectileVfx kind: "ARROW" | "ASTRAL" | "BOLT" | "ORB" | "VOID" | "STARBOLT"
	-- Where it leaves the hero: "CHEST" (default: the bow's nock at release, else the chest) |
	-- "LEFT_HAND" | "STAFF_TIP" | "NOCK" (the bow's nock, followed live while a charge plays)
	Origin: string?,
	ImpactStyle: string?, -- projectile impact: "BURST" (default) | "IMPLODE" (collapses inward, then flashes)
	Scale: number?, -- projectile or slash size multiplier
	Arc: number?, -- studs of lift at mid-flight per 10 studs of distance
	Trail: number?, -- trail lifetime, seconds
	Impact: number?, -- impact burst diameter, studs
	-- VOLLEY
	Count: number?, -- arrows in the volley (the centre one hits; the rest fan out)
	Spread: number?, -- fan half-angle in degrees
	Pierce: number?, -- studs the centre arrow carries on past the target
	Rings: boolean?, -- rings along the centre arrow's path
	-- RICOCHET: bounce arrows from the target to the enemies the hit carried on to (Radius: how
	-- far around the target to look for them).
	Bounces: number?,
	-- TWIN: where along the flight the arrow splits (0..1).
	Split: number?,
	-- STORM: a flare climbs from the bow, a sigil opens, then one wave of arrows per damage tick.
	FlareHeight: number?,
	SigilRadius: number?,
	RainPerWave: number?,
	RainHeight: number?, -- CONSTELLATION / THUNDERHEAD / STARFALL: how high over the aim point the figure, storm ring or chart hangs
	-- Area styles
	Radius: number?, -- studs: cone reach, tremor, tempest, crystal field, healing circle, taunt
	Slashes: number?, -- TEMPEST: slash arcs around the target. WAKE: slash arcs per wave
	Spikes: number?, -- CRYSTALS / TREMOR: spikes at the centre (plus one under each hit enemy)
	SpinRadius: number?, -- GILDED_FRENZY: the whirlwind's reach after the slam (the kit's SpinRadius)
	PillarHeight: number?, -- PILLAR: column height, studs
	Linger: number?, -- seconds a ground effect or shell lasts after impact (PIERCER: the ribbon's fade)
	Implode: boolean?, -- TEMPEST: a dark sphere collapses before the burst (rift)
	-- BEAM: must match the kit's BEAM_LINE (SecondaryParam, BeamWidth).
	Length: number?, -- studs from the attacker's feet
	Width: number?, -- studs across (PIERCER: the ribbon's width when fresh)
	-- SINGULARITY
	Core: number?, -- event sphere diameter, studs
	Tether: boolean?, -- a flickering line from the caster's left hand to the hole while it forms
	Shake: number?, -- camera shake for the local player's own hero
}

export type Recipe = {
	Palette: Palette,
	Basic: TierRecipe,
	Special: TierRecipe,
	Skill: TierRecipe,
}

local SkillVfxCatalog = {}

-- Weapon type -> archetype, to read a hero's tick timing from ArchetypeCombatSkills.
SkillVfxCatalog.WeaponArchetype = table.freeze({
	BOW = "Marksman",
	SWORD_SHIELD = "Vanguard",
	DAGGERS = "Striker",
	AXE = "Berserker",
	STAFF = "Scholar",
	TOME = "Healer",
})

-- Every Style SkillVfx knows, per tier.
SkillVfxCatalog.Styles = table.freeze({
	Basic = table.freeze({ DIAGONAL_SLASH = true, GILT_CLEAVE = true, GILT_CUT = true, SHOT = true, BOLT = true, SLASH = true }),
	Special = table.freeze({ BEACON_BASH = true, TWIN_WICKS = true, REFRACTION = true, POLISHED_BASH = true, LAST_STAND = true, MIRROR_STEP = true, RICOCHET = true, VOLLEY = true, CLEAVE = true, CROSS = true, TREMOR = true, CHAIN = true, MEND = true, PLUNGE = true, BEAM = true, PIERCER = true, WHIRL = true }),
	Skill = table.freeze({ THUNDERHEAD = true, STARFALL = true, LIGHTHOUSE = true, ROAD_HOME = true, HALL_OF_MIRRORS = true, LOOKING_GLASS = true, GILDED_FRENZY = true, SHATTERDANCE = true, TWIN = true, STORM = true, BULWARK = true, TEMPEST = true, CRYSTALS = true, PILLAR = true, SANCTUARY = true, WAKE = true, SINGULARITY = true, CONSTELLATION = true, EXECUTE = true }),
})

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

-- Weapon defaults: the look of a hero without its own entry. Radii match the archetype kits.
SkillVfxCatalog.Weapons = table.freeze({
	BOW = {
		Palette = { Primary = rgb(255, 226, 160), Secondary = rgb(255, 196, 92), Core = rgb(255, 250, 230) },
		Basic = { Style = "SHOT", Projectile = "ARROW", Scale = 1.0, Arc = 0.35, Trail = 0.12, Impact = 1.6 },
		Special = { Style = "VOLLEY", Projectile = "ARROW", Scale = 1.25, Arc = 0.15, Trail = 0.18, Impact = 2.6, Count = 3, Spread = 7, Pierce = 10, Rings = true },
		Skill = { Style = "STORM", Projectile = "ARROW", Scale = 1.3, Trail = 0.2, Impact = 2.0, FlareHeight = 26, SigilRadius = 16, RainPerWave = 4, RainHeight = 30, Shake = 0.2 },
	},
	SWORD_SHIELD = {
		Palette = { Primary = rgb(235, 240, 255), Secondary = rgb(255, 214, 120), Core = rgb(255, 255, 255) },
		Basic = { Style = "SLASH", Scale = 1.0, Impact = 1.6 },
		Special = { Style = "CLEAVE", Scale = 1.2, Radius = 10, Impact = 2.2 },
		Skill = { Style = "BULWARK", Radius = 25, Linger = 6, Impact = 3, Shake = 0.2 },
	},
	DAGGERS = {
		Palette = { Primary = rgb(220, 235, 255), Secondary = rgb(150, 190, 255), Core = rgb(255, 255, 255) },
		Basic = { Style = "SLASH", Scale = 0.8, Impact = 1.2 },
		Special = { Style = "CROSS", Scale = 1.0, Impact = 1.8 },
		Skill = { Style = "TEMPEST", Radius = 12, Slashes = 6, Impact = 3, Shake = 0.2 },
	},
	AXE = {
		Palette = { Primary = rgb(150, 230, 255), Secondary = rgb(120, 160, 200), Core = rgb(235, 250, 255) },
		Basic = { Style = "SLASH", Scale = 1.2, Impact = 1.8 },
		Special = { Style = "TREMOR", Radius = 8, Spikes = 3, Impact = 2.4 },
		Skill = { Style = "CRYSTALS", Radius = 18, Spikes = 5, Impact = 3, Linger = 1.2, Shake = 0.25 },
	},
	STAFF = {
		Palette = { Primary = rgb(150, 140, 255), Secondary = rgb(110, 210, 255), Core = rgb(240, 240, 255) },
		Basic = { Style = "BOLT", Projectile = "ORB", Scale = 1.0, Arc = 0.1, Trail = 0.2, Impact = 1.8 },
		Special = { Style = "CHAIN", Projectile = "ORB", Scale = 1.1, Arc = 0.05, Trail = 0.2, Impact = 2.0, Radius = 14 },
		Skill = { Style = "PILLAR", Radius = 20, PillarHeight = 40, Linger = 3, Impact = 4, Shake = 0.3 },
	},
	TOME = {
		Palette = { Primary = rgb(255, 245, 190), Secondary = rgb(120, 255, 160), Core = rgb(255, 255, 240) },
		Basic = { Style = "BOLT", Projectile = "ORB", Scale = 1.0, Arc = 0.15, Trail = 0.18, Impact = 1.6 },
		Special = { Style = "MEND", Projectile = "ORB", Scale = 1.1, Arc = 0.1, Trail = 0.2, Impact = 2.0 },
		Skill = { Style = "SANCTUARY", Radius = 25, PillarHeight = 14, Linger = 1.2, Impact = 3 },
	},
} :: { [string]: Recipe })

SkillVfxCatalog.Heroes = table.freeze({
	-- Marksman ---------------------------------------------------------------------------------
	-- Wind-Step Shot / Piercing Gale Volley / Sylphid Arrow Storm: wind cyan and emerald.
	hero_jenna = {
		Palette = { Primary = rgb(120, 235, 255), Secondary = rgb(90, 255, 170), Core = rgb(225, 255, 250) },
		Basic = { Style = "SHOT", Projectile = "ARROW", Scale = 1.0, Arc = 0.35, Trail = 0.15, Impact = 1.8 },
		Special = { Style = "VOLLEY", Projectile = "ARROW", Scale = 1.3, Arc = 0.12, Trail = 0.22, Impact = 2.8, Count = 3, Spread = 7, Pierce = 12, Rings = true },
		Skill = { Style = "STORM", Projectile = "ARROW", Scale = 1.3, Trail = 0.22, Impact = 2.2, FlareHeight = 28, SigilRadius = 16, RainPerWave = 4, RainHeight = 32, Shake = 0.22 },
	},
	-- Leafwind Arrow / Thornbriar Volley / Canopy's Wrath: forest green and silver, pale leaf core.
	hero_aeli = {
		Palette = { Primary = rgb(120, 220, 120), Secondary = rgb(200, 210, 215), Core = rgb(225, 255, 220) },
		Basic = { Style = "SHOT", Projectile = "ARROW", Scale = 1.0, Arc = 0.3, Trail = 0.16, Impact = 1.8 },
		Special = { Style = "VOLLEY", Projectile = "ARROW", Scale = 1.25, Arc = 0.12, Trail = 0.22, Impact = 2.6, Count = 3, Spread = 7, Pierce = 12, Rings = true },
		Skill = { Style = "STORM", Projectile = "ARROW", Scale = 1.25, Trail = 0.22, Impact = 2.2, FlareHeight = 28, SigilRadius = 16, RainPerWave = 4, RainHeight = 32, Shake = 0.22 },
	},
	-- Astral Arrow / Nebula Piercer / Constellation Judgment: violet and star white-gold, cooling
	-- to deep nebula indigo. Nebula Piercer is one star-bolt charged on the string that leaves a
	-- fading ribbon; Constellation Judgment draws the Archer (VfxMath.ARCHER) over the target and
	-- drops its sixteen stars as bolts.
	hero_astrea = {
		Palette = { Primary = rgb(190, 150, 255), Secondary = rgb(255, 225, 140), Core = rgb(255, 255, 255), Accent = rgb(84, 52, 190) },
		Basic = { Style = "SHOT", Projectile = "ASTRAL", Scale = 1.0, Arc = 0.25, Trail = 0.18, Impact = 2.0 },
		Special = { Style = "PIERCER", Projectile = "STARBOLT", Origin = "NOCK", Scale = 1.3, Arc = 0, Trail = 0.3, Impact = 3.4, Pierce = 14, Rings = true, Width = 1.2, Linger = 0.75, Shake = 0.1 },
		Skill = { Style = "CONSTELLATION", Projectile = "STARBOLT", Origin = "NOCK", Scale = 0.9, Trail = 0.22, Impact = 2.6, Radius = 16, FlareHeight = 30, RainHeight = 20, Shake = 0.28 },
	},

	-- Vanguard ---------------------------------------------------------------------------------
	-- Bastion Strike / Aegis Shield Bash / Fortress Bulwark: steel white and gold.
	hero_aaron = {
		Palette = { Primary = rgb(235, 240, 255), Secondary = rgb(255, 210, 110), Core = rgb(255, 255, 255) },
		Basic = { Style = "SLASH", Scale = 1.0, Impact = 1.6 },
		Special = { Style = "CLEAVE", Scale = 1.2, Radius = 10, Impact = 2.4 },
		Skill = { Style = "BULWARK", Radius = 25, Linger = 6, Impact = 3, Shake = 0.2 },
	},
	-- Molten Cleave / Magma Breaker / Infernal Juggernaut: molten orange and ember red.
	hero_ignis = {
		Palette = { Primary = rgb(255, 140, 40), Secondary = rgb(255, 70, 30), Core = rgb(255, 230, 150) },
		Basic = { Style = "SLASH", Scale = 1.1, Impact = 1.8 },
		Special = { Style = "CLEAVE", Scale = 1.3, Radius = 10, Impact = 2.6 },
		Skill = { Style = "BULWARK", Radius = 25, Linger = 6, Impact = 3.4, Shake = 0.3 },
	},
	-- Abyssal Reap / Dread Shockwave / Obsidian Bastion: abyssal violet and black glass.
	hero_morrigan = {
		Palette = { Primary = rgb(150, 80, 220), Secondary = rgb(40, 20, 60), Core = rgb(220, 180, 255) },
		Basic = { Style = "SLASH", Scale = 1.1, Impact = 1.6 },
		Special = { Style = "CLEAVE", Scale = 1.3, Radius = 10, Impact = 2.4 },
		Skill = { Style = "BULWARK", Radius = 25, Linger = 6, Impact = 3.2, Shake = 0.25 },
	},

	-- Striker ----------------------------------------------------------------------------------
	-- Gloam Cut / Nightfall Fangs / Abyssal Wake: smoky black and cold blue. Nightfall Fangs'
	-- wind-up draws his leap (a take-off burst, a streak to the top of the flip and the dive onto
	-- the target); Abyssal Wake's marks the wake's circle closing in, then he flashes round it (WAKE
	-- in SkillVfx: streaks, trails on him, afterimages, Slashes crescents inside per flash).
	hero_han = {
		Palette = { Primary = rgb(70, 140, 255), Secondary = rgb(22, 24, 34), Core = rgb(170, 215, 255) },
		Basic = { Style = "SLASH", Scale = 1.05, Impact = 1.6 },
		Special = { Style = "PLUNGE", Scale = 1.35, Radius = 5, Impact = 2.6, Shake = 0.15 },
		Skill = { Style = "WAKE", Radius = 12, Slashes = 3, Linger = 0.35, Impact = 3.4, Shake = 0.25 },
	},
	-- Twin Fang Cut / Shadow Rend / Phantom Lotus Execution: shadow purple and lotus pink.
	hero_velkist = {
		Palette = { Primary = rgb(190, 110, 255), Secondary = rgb(255, 120, 200), Core = rgb(255, 220, 245) },
		Basic = { Style = "SLASH", Scale = 0.8, Impact = 1.2 },
		Special = { Style = "CROSS", Scale = 1.2, Impact = 2.0 },
		Skill = { Style = "TEMPEST", Radius = 12, Slashes = 8, Impact = 3.2, Shake = 0.22 },
	},
	-- Void Lance Strike / Rift Sever / Dimensional Cataclysm: void indigo and rift cyan.
	hero_archon = {
		Palette = { Primary = rgb(90, 220, 255), Secondary = rgb(60, 30, 140), Core = rgb(230, 250, 255) },
		Basic = { Style = "SLASH", Scale = 0.9, Impact = 1.4 },
		Special = { Style = "CROSS", Scale = 1.3, Impact = 2.2 },
		Skill = { Style = "TEMPEST", Radius = 12, Slashes = 6, Impact = 4, Implode = true, Shake = 0.3 },
	},

	-- Ravenclaw Cut / Umbral Crosscut / Midnight Requiem: amber steel on smoky black.
	hero_edis = {
		Palette = { Primary = rgb(255, 176, 86), Secondary = rgb(48, 40, 56), Core = rgb(255, 238, 205) },
		Basic = { Style = "SLASH", Scale = 0.9, Impact = 1.3 },
		Special = { Style = "CROSS", Scale = 1.25, Impact = 2.1 },
		Skill = { Style = "TEMPEST", Radius = 12, Slashes = 10, Impact = 3.6, Shake = 0.28 },
	},

	-- Berserker ------------------------------------------------------------------------------------
	-- Ironvein Chop / Bedrock Sundering / Tunnelbreaker Fault: brass gold and slate stone.
	hero_gide = {
		Palette = { Primary = rgb(215, 175, 95), Secondary = rgb(115, 110, 102), Core = rgb(255, 235, 190) },
		Basic = { Style = "SLASH", Scale = 1.2, Impact = 1.8 },
		Special = { Style = "TREMOR", Radius = 8, Spikes = 3, Impact = 2.4 },
		Skill = { Style = "CRYSTALS", Radius = 18, Spikes = 6, Impact = 3, Linger = 1.4, Shake = 0.25 },
	},
	-- Warbrand Cleave / Reaver's Whirl / Headsman's Verdict: blood crimson on dark maroon, a
	-- pale steel core and a dull gold accent. Reaver's Whirl sweeps crescents a full circle round
	-- him (Radius = the kit's WHIRLWIND reach); Headsman's Verdict is one tall vertical cut.
	hero_rhyman = {
		Palette = { Primary = rgb(214, 52, 64), Secondary = rgb(96, 26, 38), Core = rgb(255, 232, 214), Accent = rgb(226, 178, 92) },
		Basic = { Style = "SLASH", Scale = 1.3, Impact = 1.9 },
		Special = { Style = "WHIRL", Radius = 9, Scale = 1.0, Impact = 2.2, Shake = 0.12 },
		Skill = { Style = "EXECUTE", Radius = 4, Scale = 1.0, PillarHeight = 16, Impact = 4.5, Linger = 0.9, Shake = 0.4 },
	},
	-- Riftsteel Cleave / Resonance Tremor / Crystalline Excavation: crystal cyan and stone.
	hero_catio = {
		Palette = { Primary = rgb(130, 235, 255), Secondary = rgb(150, 140, 120), Core = rgb(230, 255, 255) },
		Basic = { Style = "SLASH", Scale = 1.2, Impact = 1.8 },
		Special = { Style = "TREMOR", Radius = 8, Spikes = 3, Impact = 2.4 },
		Skill = { Style = "CRYSTALS", Radius = 18, Spikes = 6, Impact = 3, Linger = 1.4, Shake = 0.25 },
	},

	-- Scholar ----------------------------------------------------------------------------------
	-- Cinder Spark / Arcing Hearthbolt / Dawnstone Convergence: warm amber-gold and hearthstone glow.
	hero_shurn = {
		Palette = { Primary = rgb(255, 195, 95), Secondary = rgb(215, 130, 55), Core = rgb(255, 245, 215) },
		Basic = { Style = "BOLT", Projectile = "ORB", Scale = 0.95, Arc = 0.1, Trail = 0.2, Impact = 1.8 },
		Special = { Style = "CHAIN", Projectile = "ORB", Scale = 1.1, Arc = 0.05, Trail = 0.2, Impact = 2.1, Radius = 14 },
		Skill = { Style = "PILLAR", Radius = 20, PillarHeight = 42, Linger = 3, Impact = 4.2, Shake = 0.28 },
	},
	-- Null Bolt / Singularity Lance / Event Horizon: void violet on black, white-violet core, gold
	-- accent (docs/vane-spell-animations-plan.md). Null Bolt is flicked from the left hand and
	-- swallows its hit; Singularity Lance is a straight laser off the staff tip; Event Horizon
	-- is a black hole that pulses with every tick and collapses on the last.
	hero_vane = {
		Palette = { Primary = rgb(170, 80, 255), Secondary = rgb(30, 16, 44), Core = rgb(240, 220, 255), Accent = rgb(225, 180, 90) },
		Basic = { Style = "BOLT", Projectile = "VOID", Origin = "LEFT_HAND", ImpactStyle = "IMPLODE", Scale = 0.9, Arc = 0, Trail = 0.18, Impact = 1.9 },
		Special = { Style = "BEAM", Origin = "STAFF_TIP", Length = 36, Width = 4, Impact = 2.2, Linger = 0.3, Shake = 0.12 },
		Skill = { Style = "SINGULARITY", Radius = 16, Core = 2.6, Impact = 5, Linger = 0.4, Shake = 0.3, Tether = true },
	},
	-- Ruby Firebolt / Wildfire Chain / Crimson Hellfire Pillar: crimson and flame orange.
	hero_eolka = {
		Palette = { Primary = rgb(255, 60, 60), Secondary = rgb(255, 150, 40), Core = rgb(255, 225, 180) },
		Basic = { Style = "BOLT", Projectile = "ORB", Scale = 1.0, Arc = 0.1, Trail = 0.22, Impact = 2.0 },
		Special = { Style = "CHAIN", Projectile = "ORB", Scale = 1.15, Arc = 0.05, Trail = 0.22, Impact = 2.2, Radius = 14 },
		Skill = { Style = "PILLAR", Radius = 20, PillarHeight = 45, Linger = 3, Impact = 4.5, Shake = 0.3 },
	},
	-- Solar Ray / Corona Arc / Supernova Starfall: solar gold and white-hot.
	hero_solaris = {
		Palette = { Primary = rgb(255, 210, 70), Secondary = rgb(255, 130, 40), Core = rgb(255, 255, 230) },
		Basic = { Style = "BOLT", Projectile = "BOLT", Scale = 1.1, Arc = 0.05, Trail = 0.25, Impact = 2.0 },
		Special = { Style = "CHAIN", Projectile = "ORB", Scale = 1.2, Arc = 0.05, Trail = 0.25, Impact = 2.4, Radius = 14 },
		Skill = { Style = "PILLAR", Radius = 20, PillarHeight = 60, Linger = 3, Impact = 6, Shake = 0.35 },
	},

	-- Healer -----------------------------------------------------------------------------------
	-- Emerald Bolt / Verdant Mend / Sanctuary Miracle: emerald and soft gold.
	hero_valeria = {
		Palette = { Primary = rgb(90, 255, 150), Secondary = rgb(255, 235, 150), Core = rgb(235, 255, 240) },
		Basic = { Style = "BOLT", Projectile = "ORB", Scale = 1.0, Arc = 0.15, Trail = 0.2, Impact = 1.6 },
		Special = { Style = "MEND", Projectile = "ORB", Scale = 1.1, Arc = 0.1, Trail = 0.22, Impact = 2.0 },
		Skill = { Style = "SANCTUARY", Radius = 25, PillarHeight = 16, Linger = 1.4, Impact = 3 },
	},
	-- Runeward Bolt / Compass Mend / Vitality Covenant: sage-emerald rune light and compass gold.
	hero_diran = {
		Palette = { Primary = rgb(110, 235, 165), Secondary = rgb(245, 210, 115), Core = rgb(245, 255, 235) },
		Basic = { Style = "BOLT", Projectile = "ORB", Scale = 1.05, Arc = 0.14, Trail = 0.2, Impact = 1.8 },
		Special = { Style = "MEND", Projectile = "ORB", Scale = 1.15, Arc = 0.1, Trail = 0.22, Impact = 2.1 },
		Skill = { Style = "SANCTUARY", Radius = 25, PillarHeight = 18, Linger = 1.5, Impact = 3.2 },
	},
	-- Liora (Battle Pass): lantern amber and brass over warm white, with her night indigo.
	-- Wayfarer's Spark: an ember from the tome. Twin Wicks: two flames curl in on the target and a
	-- mote mends each healed ally. The Road Home: the lantern raised high, a column on her, light on
	-- every squad hero, and three Waystone lanterns on posts (Radius = the lanterns' healing radius).
	hero_liora = {
		Palette = { Primary = rgb(255, 178, 74), Secondary = rgb(232, 192, 112), Core = rgb(255, 246, 222), Accent = rgb(70, 76, 140) },
		Basic = { Style = "BOLT", Projectile = "ORB", Origin = "LEFT_HAND", Scale = 0.95, Arc = 0.15, Trail = 0.22, Impact = 1.7 },
		Special = { Style = "TWIN_WICKS", Projectile = "ORB", Origin = "LEFT_HAND", Scale = 0.9, Arc = 0.12, Trail = 0.26, Impact = 2.3 },
		Skill = { Style = "ROAD_HOME", Radius = 10, PillarHeight = 16, Linger = 1.4, Impact = 3.2, Shake = 0.15 },
	},

	-- The Gilded Mirror (docs/gilded-mirror-plan.md §6.2): gilt and glass over each hero's rarity colour.
	-- Glint Shot / Ricochet / Twin Reflection, from her reference art: glowing crimson arrows with long,
	-- laser-like trails and gilt sparks. Ricochet glints off the target and bounces on to the next
	-- enemy; Twin Reflection's held draw glows, then the arrow shatters through a gilt mirror
	-- mid-flight into two halves, one per target.
	hero_isabelle = {
		Palette = { Primary = rgb(255, 46, 84), Secondary = rgb(212, 175, 90), Core = rgb(255, 222, 228), Accent = rgb(150, 14, 40) },
		Basic = { Style = "SHOT", Projectile = "ARROW", Scale = 1.0, Arc = 0.12, Trail = 0.3, Impact = 1.8 },
		Special = { Style = "RICOCHET", Projectile = "ARROW", Scale = 1.4, Arc = 0.1, Trail = 0.4, Impact = 3.0, Bounces = 1, Radius = 14 },
		Skill = { Style = "TWIN", Projectile = "ARROW", Origin = "NOCK", Scale = 1.6, Arc = 0.05, Trail = 0.45, Impact = 3.6, Split = 0.42, Radius = 16, Shake = 0.3 },
	},
	-- Gilt Cut: an X of teal and gilt crescents. Mirror Step: a glass afterimage where she stood, a
	-- streak to behind the target and a lance-bright stab through it. Shatterdance: five glass
	-- clones of Nyx stand before mirror panes around the target; each in turn lunges in, slashes
	-- and shatters, then a shockwave over the skill's radius.
	hero_nyx = {
		Palette = { Primary = rgb(40, 226, 196), Secondary = rgb(212, 175, 90), Core = rgb(235, 255, 250), Accent = rgb(12, 110, 104) },
		Basic = { Style = "GILT_CUT", Scale = 0.9, Impact = 1.6 },
		Special = { Style = "MIRROR_STEP", Impact = 2.6, Shake = 0.15 },
		Skill = { Style = "SHATTERDANCE", Radius = 12, Impact = 3.4, Shake = 0.25 },
	},
	-- From his reference art's runed sword and shield: violet glow over pearl and gilt. Gilt Edge: a
	-- diagonal cut that slices through the target (a cut line, a wake and a crescent along it). Polished Bash: the shield flashes like a mirror and a shockwave fans over the
	-- stagger cone. Looking-Glass Bulwark: a wall of mirror panes rises before him, a taunt
	-- shockwave and tethers mark every enemy in range, the wall shatters into a glass barrier, and
	-- every reflected ranged hit flies back at the shooter (PlayReflect).
	hero_caspian = {
		Palette = { Primary = rgb(226, 86, 255), Secondary = rgb(212, 175, 90), Core = rgb(255, 236, 255), Accent = rgb(150, 60, 220) },
		Basic = { Style = "DIAGONAL_SLASH", Scale = 1.1, Impact = 1.8 },
		Special = { Style = "POLISHED_BASH", Radius = 10, Impact = 2.8, Shake = 0.15 },
		Skill = { Style = "LOOKING_GLASS", Radius = 25, Linger = 6, Impact = 3.4, Shake = 0.3 },
	},
	-- From her reference art's halo and grimoire glow: periwinkle light, pale glass blue, white,
	-- and her gilt trim. Shard Bolt: a glass shard leaves her halo and flies to the target. Refraction: the three halo
	-- shards fly to the staff tip and join into a prism; the prism breaks on the target in a
	-- triangle of glass rings and splits into three shards that fly on to the other enemies hit.
	-- Hall of Mirrors: four mirror crystals rise around the target over a floor sigil and fire
	-- beams into it (and at every enemy inside) on every pulse, then shatter.
	hero_seraphine = {
		Palette = { Primary = rgb(130, 140, 255), Secondary = rgb(190, 215, 255), Core = rgb(248, 248, 255), Accent = rgb(212, 175, 90) },
		Basic = { Style = "BOLT", Projectile = "SHARD", Origin = "HALO", Scale = 1.1, Arc = 0.08, Trail = 0.22, Impact = 1.9 },
		Special = { Style = "REFRACTION", Projectile = "PRISM", Origin = "STAFF_TIP", Scale = 1.3, Arc = 0.04, Trail = 0.3, Impact = 2.8, Radius = 14, Bounces = 3, Shake = 0.15 },
		Skill = { Style = "HALL_OF_MIRRORS", Radius = 16, Spikes = 4, Impact = 3.2, Shake = 0.25 },
	},
	-- Gilt Cleave / Last Stand / Gilded Frenzy: hot rose frenzy lightning and gilt shards; the slam
	-- erupts into rose-gold crystals and wraps his greataxe in rose energy for 4 s.
	hero_rook = {
		Palette = { Primary = rgb(255, 76, 148), Secondary = rgb(212, 175, 90), Core = rgb(255, 234, 242), Accent = rgb(255, 214, 120) },
		Basic = { Style = "GILT_CLEAVE", Scale = 1.4, Impact = 2.4 },
		Special = { Style = "LAST_STAND", Radius = 8, Impact = 3.2, Shake = 0.2 },
		Skill = { Style = "GILDED_FRENZY", Radius = 18, SpinRadius = 12, Spikes = 8, Impact = 3.8, Linger = 1.2, Shake = 0.35 },
	},
	-- From his design's beacon: white-gold beam light, gilt, white and harbour navy. Harbor Cut: a
	-- level cut. Beacon Bash: the shield flares like a lighthouse lens and a cone of light runs over
	-- the flash's reach. The Last Lighthouse: the Beacon blazes over his head, a beam sweeps one full
	-- circle over the taunt radius, and a white-gold barrier shell stays round him; what is left of it
	-- when it ends flies to the squad as healing light (PlayHarborLight).
	hero_halcyon = {
		Palette = { Primary = rgb(255, 240, 200), Secondary = rgb(214, 172, 80), Core = rgb(255, 255, 255), Accent = rgb(20, 34, 70) },
		Basic = { Style = "SLASH", Scale = 1.1, Impact = 1.8 },
		Special = { Style = "BEACON_BASH", Radius = 10, Impact = 2.8, Shake = 0.15 },
		Skill = { Style = "LIGHTHOUSE", Radius = 25, Linger = 6, Impact = 3.4, Shake = 0.3 },
	},

	-- Roster expansion (docs/hero-roster-expansion-concept.md) ----------------------------------
	-- Each keeps its archetype's styles, tuned and painted in its own palette, with its own sounds;
	-- Orin and Wren draw their Skills with their own styles.

	-- Bram: Watchman's Cut / Gatebreaker Shove / Palisade Stand: torch amber and slate steel.
	hero_bram = {
		Palette = { Primary = rgb(212, 154, 74), Secondary = rgb(140, 150, 160), Core = rgb(255, 236, 196), Accent = rgb(70, 74, 82) },
		Basic = { Style = "SLASH", Scale = 1.05, Impact = 1.6, Sound = { Cast = "VanguardBasic", CastPitch = 0.9, CastVolume = 0.85 } },
		Special = { Style = "CLEAVE", Scale = 1.25, Radius = 10, Impact = 2.6, Shake = 0.12,
			Sound = { Cast = "VanguardSpecial", CastPitch = 0.92, CastVolume = 0.9, Impact = "HammerImpact", ImpactPitch = 1.05, ImpactVolume = 0.7 } },
		Skill = { Style = "BULWARK", Radius = 25, Linger = 6, Impact = 3.2, Shake = 0.22,
			Sound = { Cast = "HammerImpact", CastPitch = 1.15, CastVolume = 0.7, Impact = "FortressAegis", ImpactVolume = 0.95, Extra = { { Key = "HammerImpact", DelayFromStart = 0.16, Pitch = 1.25, VolumeScale = 0.55 }, { Key = "VanguardSkill", DelayFromStart = 0.05, Pitch = 0.92, VolumeScale = 0.8 } } } },
	},
	-- Kestrel: Featherline Shot / Split-Shaft Volley / Watchfire Rain: copper ember and pale gold,
	-- a red watchfire flare; her lookout whistle opens the Skill.
	hero_kestrel = {
		Palette = { Primary = rgb(224, 122, 72), Secondary = rgb(240, 200, 120), Core = rgb(255, 240, 214), Accent = rgb(196, 52, 40) },
		Basic = { Style = "SHOT", Projectile = "ARROW", Scale = 1.0, Arc = 0.32, Trail = 0.14, Impact = 1.7, Sound = { Cast = "MarksmanBasic", CastPitch = 1.08, CastVolume = 0.85 } },
		Special = { Style = "VOLLEY", Projectile = "ARROW", Scale = 1.25, Arc = 0.12, Trail = 0.2, Impact = 2.6, Count = 3, Spread = 8, Pierce = 12, Rings = true,
			Sound = { Cast = "MarksmanSpecial", CastPitch = 1.06, CastVolume = 0.9, Impact = "HitCrit", ImpactVolume = 0.6 } },
		Skill = { Style = "STORM", Projectile = "ARROW", Scale = 1.25, Trail = 0.22, Impact = 2.2, FlareHeight = 28, SigilRadius = 16, RainPerWave = 4, RainHeight = 32, Shake = 0.2,
			Sound = { Charge = "WhistleRecall", Cast = "MarksmanSkill", CastVolume = 0.95, Extra = { { Key = "BarrageVolley", DelayFromStart = 0.32, VolumeScale = 0.75 } } } },
	},
	-- Corvin: Gutter Flick / Cross-Street Feint / Cobblestone Flurry: cold steel cyan and spark silver.
	hero_corvin = {
		Palette = { Primary = rgb(98, 196, 216), Secondary = rgb(216, 228, 236), Core = rgb(240, 252, 255), Accent = rgb(40, 52, 60) },
		Basic = { Style = "SLASH", Scale = 0.8, Impact = 1.2, Sound = { Cast = "SlashDagger", CastPitch = 1.08, CastVolume = 0.85 } },
		Special = { Style = "CROSS", Scale = 1.15, Impact = 2.0, Shake = 0.08,
			Sound = { Cast = "WhipCrack", CastPitch = 1.15, CastVolume = 0.7, Extra = { { Key = "StrikerSpecial", DelayFromStart = 0.08, VolumeScale = 0.85 } } } },
		Skill = { Style = "TEMPEST", Radius = 12, Slashes = 8, Impact = 3.0, Shake = 0.2,
			Sound = { Charge = "KatanaUnsheath", Cast = "TwinBladeTempest", CastVolume = 0.95, Impact = "HitCrit", ImpactVolume = 0.7 } },
	},
	-- Tamsin: Lampfire Bolt / Oil-Wick Balm / Lampkeeper's Vigil: seafoam phosphor and cream, the
	-- Velmari gill-wheel under the squad.
	hero_tamsin = {
		Palette = { Primary = rgb(92, 224, 184), Secondary = rgb(240, 230, 184), Core = rgb(236, 255, 246), Accent = rgb(40, 96, 104) },
		Basic = { Style = "BOLT", Projectile = "ORB", Scale = 1.0, Arc = 0.18, Trail = 0.22, Impact = 1.7, Sound = { Cast = "HealerBasic", CastPitch = 1.06, CastVolume = 0.82 } },
		Special = { Style = "MEND", Projectile = "ORB", Scale = 1.1, Arc = 0.12, Trail = 0.24, Impact = 2.1,
			Sound = { Cast = "HealerSpecial", CastPitch = 1.04, CastVolume = 0.85, Impact = "LightChimeSparkle", ImpactPitch = 1.1, ImpactVolume = 0.6 } },
		Skill = { Style = "SANCTUARY", Radius = 25, PillarHeight = 16, Linger = 1.4, Impact = 3,
			Sound = { Cast = "SanctuaryMiracle", CastPitch = 1.04, CastVolume = 0.95, Extra = { { Key = "Heal", DelayFromStart = 0.2, VolumeScale = 0.7 } } } },
	},
	-- Orin: Copper-Arc Spark / Forked Cairn-Bolt / Highland Tempest: storm blue and hammered copper.
	-- Highland Tempest: a copper storm ring and three thunderbolts, one per server tick (THUNDERHEAD).
	hero_orin = {
		Palette = { Primary = rgb(85, 168, 255), Secondary = rgb(217, 138, 78), Core = rgb(232, 246, 255), Accent = rgb(34, 44, 66) },
		Basic = { Style = "BOLT", Projectile = "BOLT", Scale = 1.0, Arc = 0.05, Trail = 0.2, Impact = 1.8, Sound = { Cast = "LightningArc", CastPitch = 1.2, CastVolume = 0.55 } },
		Special = { Style = "CHAIN", Projectile = "BOLT", Scale = 1.1, Arc = 0.04, Trail = 0.22, Impact = 2.2, Radius = 14, Shake = 0.08,
			Sound = { Cast = "ScholarSpecial", CastVolume = 0.85, Impact = "LightningArc", ImpactVolume = 0.75 } },
		Skill = { Style = "THUNDERHEAD", Radius = 20, RainHeight = 26, Linger = 2.2, Impact = 3.2, Shake = 0.22 },
	},
	-- Pell: Starplate Slash / Astrolabe Bash / Halcyr Ward: lapis starlight and brass.
	hero_pell = {
		Palette = { Primary = rgb(109, 148, 255), Secondary = rgb(230, 194, 110), Core = rgb(236, 242, 255), Accent = rgb(36, 46, 110) },
		Basic = { Style = "SLASH", Scale = 1.0, Impact = 1.6, Sound = { Cast = "VanguardBasic", CastPitch = 1.04, CastVolume = 0.85 } },
		Special = { Style = "CLEAVE", Scale = 1.2, Radius = 10, Impact = 2.4, Shake = 0.1,
			Sound = { Cast = "VanguardSpecial", CastVolume = 0.88, Impact = "ChronoEchoChime", ImpactPitch = 1.2, ImpactVolume = 0.55 } },
		Skill = { Style = "BULWARK", Radius = 25, Linger = 6, Impact = 3.2, Shake = 0.2,
			Sound = { Cast = "VanguardSkill", CastVolume = 0.92, Impact = "LightChimeSparkle", ImpactPitch = 0.9, ImpactVolume = 0.8 } },
	},
	-- Mira: Comet Nick / Shooting-Star Cross / Meteor Dash: star cyan and comet rose.
	hero_mira = {
		Palette = { Primary = rgb(100, 224, 255), Secondary = rgb(255, 138, 212), Core = rgb(255, 240, 252), Accent = rgb(70, 40, 120) },
		Basic = { Style = "SLASH", Scale = 0.8, Impact = 1.2, Sound = { Cast = "StrikerBasic", CastPitch = 1.15, CastVolume = 0.82 } },
		Special = { Style = "CROSS", Scale = 1.15, Impact = 2.0, Shake = 0.08,
			Sound = { Cast = "StrikerSpecial", CastPitch = 1.1, CastVolume = 0.88, Impact = "MarkDetonation", ImpactPitch = 1.25, ImpactVolume = 0.5 } },
		Skill = { Style = "TEMPEST", Radius = 12, Slashes = 10, Impact = 3.2, Shake = 0.2,
			Sound = { Charge = "ShadowStepTechnique", Cast = "FlurryEightStrikes", CastPitch = 1.08, CastVolume = 0.92, Impact = "LightChimeSparkle", ImpactVolume = 0.7 } },
	},
	-- Wren: Star-Ink Dart / Constellation Snap / Fallen Almanac: celestial gold and astral blue.
	-- Fallen Almanac: a star-chart overhead drops a blazing star-shard (STARFALL).
	hero_wren = {
		Palette = { Primary = rgb(245, 206, 98), Secondary = rgb(91, 136, 255), Core = rgb(255, 250, 230), Accent = rgb(40, 52, 120) },
		Basic = { Style = "BOLT", Projectile = "STARBOLT", Scale = 0.85, Arc = 0.1, Trail = 0.2, Impact = 1.7, Sound = { Cast = "ScholarBasic", CastPitch = 1.12, CastVolume = 0.82 } },
		Special = { Style = "CHAIN", Projectile = "ORB", Scale = 1.05, Arc = 0.05, Trail = 0.22, Impact = 2.1, Radius = 14,
			Sound = { Cast = "ScholarSpecial", CastPitch = 1.08, CastVolume = 0.85, Impact = "ChronoEchoChime", ImpactPitch = 1.3, ImpactVolume = 0.55 } },
		Skill = { Style = "STARFALL", Projectile = "STARBOLT", Scale = 1.0, Trail = 0.35, Radius = 20, RainHeight = 30, Linger = 3, Impact = 4.6, Shake = 0.28,
			Sound = { Cast = "RelicRevealMagic", CastVolume = 0.85, Impact = "SupernovaCataclysm", ImpactPitch = 1.08, ImpactVolume = 0.9 } },
	},
	-- Draxen: Sky-Iron Hew / Crater Drop / Starfall Rupture: star-forge orange and meteorite violet.
	hero_draxen = {
		Palette = { Primary = rgb(255, 122, 56), Secondary = rgb(180, 104, 255), Core = rgb(255, 236, 200), Accent = rgb(60, 30, 80) },
		Basic = { Style = "SLASH", Scale = 1.25, Impact = 1.9, Sound = { Cast = "BerserkerBasic", CastPitch = 0.92, CastVolume = 0.88 } },
		Special = { Style = "TREMOR", Radius = 8, Spikes = 4, Impact = 2.6, Shake = 0.15,
			Sound = { Cast = "BerserkerSpecial", CastPitch = 0.94, CastVolume = 0.9, Impact = "HammerImpact", ImpactPitch = 0.85, ImpactVolume = 0.8 } },
		Skill = { Style = "CRYSTALS", Radius = 18, Spikes = 7, Impact = 3.2, Linger = 1.4, Shake = 0.28,
			Sound = { Cast = "BerserkerSkill", CastVolume = 0.95, Impact = "SeismicCataclysm", ImpactVolume = 0.85 } },
	},
	-- Lyra: Dusk-Feather Arrow / Moon-Pierce Volley / Lunar Hail: moon silver and twilight violet.
	hero_lyra = {
		Palette = { Primary = rgb(200, 214, 255), Secondary = rgb(146, 107, 255), Core = rgb(250, 252, 255), Accent = rgb(52, 36, 110) },
		Basic = { Style = "SHOT", Projectile = "ASTRAL", Scale = 1.0, Arc = 0.25, Trail = 0.2, Impact = 1.8, Sound = { Cast = "MarksmanBasic", CastPitch = 1.14, CastVolume = 0.82 } },
		Special = { Style = "VOLLEY", Projectile = "ARROW", Scale = 1.3, Arc = 0.1, Trail = 0.26, Impact = 2.8, Count = 3, Spread = 6, Pierce = 14, Rings = true,
			Sound = { Cast = "RailBeamPierce", CastPitch = 1.15, CastVolume = 0.75, Extra = { { Key = "MarksmanSpecial", VolumeScale = 0.6 } } } },
		Skill = { Style = "STORM", Projectile = "ASTRAL", Scale = 1.2, Trail = 0.26, Impact = 2.4, FlareHeight = 30, SigilRadius = 16, RainPerWave = 5, RainHeight = 34, Shake = 0.22,
			Sound = { Cast = "MarksmanSkill", CastPitch = 1.06, CastVolume = 0.92, Impact = "ChronoEchoChime", ImpactVolume = 0.7 } },
	},
	-- Celeste: Vesper Chime / Twin Star-Hymn / Starlight Sanctuary: pearl starlight and sky gold.
	-- Twin Star-Hymn draws Liora's two-flame strike and a mote to each healed ally (TWIN_WICKS).
	hero_celeste = {
		Palette = { Primary = rgb(255, 241, 194), Secondary = rgb(156, 214, 255), Core = rgb(255, 255, 255), Accent = rgb(216, 176, 96) },
		Basic = { Style = "BOLT", Projectile = "ORB", Scale = 0.95, Arc = 0.15, Trail = 0.24, Impact = 1.7, Sound = { Cast = "HealerBasic", CastPitch = 1.15, CastVolume = 0.8 } },
		Special = { Style = "TWIN_WICKS", Projectile = "ORB", Scale = 0.95, Arc = 0.12, Trail = 0.26, Impact = 2.2,
			Sound = { Cast = "LightChimeSparkle", CastPitch = 1.12, CastVolume = 0.85, Impact = "Heal", ImpactVolume = 0.6 } },
		Skill = { Style = "SANCTUARY", Radius = 25, PillarHeight = 18, Linger = 1.6, Impact = 3.2,
			Sound = { Cast = "SanctuaryMiracle", CastPitch = 1.1, CastVolume = 0.95, Extra = { { Key = "HeroAscensionTransform", DelayFromStart = 0.15, Pitch = 1.1, VolumeScale = 0.55 } } } },
	},
} :: { [string]: Recipe })

local TIER_KEYS = table.freeze({ BASIC = "Basic", SPECIAL = "Special", SKILL = "Skill" })

-- The recipe and palette for a hero's tier, or nil when neither the hero nor its weapon has one.
function SkillVfxCatalog.Get(heroId: string?, weaponType: string?, tier: string): (TierRecipe?, Palette?)
	local recipe: Recipe? = (heroId and SkillVfxCatalog.Heroes[heroId]) or (weaponType and SkillVfxCatalog.Weapons[weaponType]) or nil
	local key = TIER_KEYS[tier]
	if not recipe or not key then
		return nil, nil
	end
	return (recipe :: any)[key], recipe.Palette
end

return table.freeze(SkillVfxCatalog)
