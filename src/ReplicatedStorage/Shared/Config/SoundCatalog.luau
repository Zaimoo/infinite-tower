--!strict
-- ReplicatedStorage/Shared/Config/SoundCatalog.luau
-- Authoritative catalog of all sound effects, background fantasy music, and ambient loops.
-- Each entry defines its uploaded asset ID, optional local Anime SFX Pack reference
-- (`SourceFile` / `StudioId` / `Variants`), audio category (SFX, Music, Ambience),
-- volume balance, pitch variance, roll-off distance, spam throttle, and slice envelope
-- (`TimeOffset`, `MaxDuration`, `FadeOutSeconds`).

local AnimeSfxManifest = require(script.Parent.AnimeSfxManifest)

export type SoundDefinition = {
	Id: string,
	StudioId: string?,
	SourceFile: string?,
	Variants: { string }?,
	Category: "SFX" | "Music" | "Ambience",
	Volume: number,
	Pitch: number?,
	PitchVariance: number?,
	RollOffMin: number?,
	RollOffMax: number?,
	Cooldown: number?,
	TimeOffset: number?,
	MaxDuration: number?,
	FadeOutSeconds: number?,
	MaxVoices: number?, -- overlapping copies allowed at once (AudioManager default 4)
}

local SoundCatalog = {}

local function freezeCatalog(entries: { [string]: SoundDefinition }): { [string]: SoundDefinition }
	for key, def in pairs(entries) do
		if def.SourceFile and def.SourceFile ~= "" then
			local studioId = AnimeSfxManifest.GetStudioId(def.SourceFile)
			assert(studioId ~= nil, ("SoundCatalog entry '%s' references unknown SourceFile '%s'"):format(key, def.SourceFile))
			if not def.StudioId or def.StudioId == "" then
				def.StudioId = studioId
			end
		end
		if def.Variants then
			for _, variantKey in ipairs(def.Variants) do
				local variantId = AnimeSfxManifest.GetStudioId(variantKey)
				assert(variantId ~= nil, ("SoundCatalog entry '%s' references unknown Variant '%s'"):format(key, variantKey))
			end
			table.freeze(def.Variants)
		end
		table.freeze(def)
	end
	return table.freeze(entries)
end

-- Curated library of uploaded Roblox audio fallbacks layered with the local Free Anime SFX Pack.
SoundCatalog.Entries = freezeCatalog({
	-- =========================================================================
	-- COMBAT: BASIC, CRIT & HIT FEEDBACK
	-- =========================================================================
	HitLight = {
		Id = "rbxassetid://126976659766267",
		SourceFile = "misc/touching_something",
		Category = "SFX",
		Volume = 0.55,
		Pitch = 1.05,
		PitchVariance = 0.08,
		RollOffMin = 8,
		RollOffMax = 65,
		Cooldown = 0.06,
		MaxVoices = 3,
		MaxDuration = 0.45,
		FadeOutSeconds = 0.1,
	},
	HitHeavy = {
		Id = "rbxassetid://101232234433592",
		SourceFile = "abilities/big_punch",
		Category = "SFX",
		Volume = 0.72,
		Pitch = 0.96,
		PitchVariance = 0.06,
		RollOffMin = 10,
		RollOffMax = 75,
		Cooldown = 0.05,
		MaxDuration = 0.85,
		FadeOutSeconds = 0.15,
	},
	HitCrit = {
		Id = "rbxassetid://79476956608476",
		SourceFile = "abilities/magic_punch",
		Category = "SFX",
		Volume = 0.85,
		Pitch = 1.04,
		PitchVariance = 0.05,
		RollOffMin = 12,
		RollOffMax = 90,
		Cooldown = 0.05,
		MaxDuration = 1.0,
		FadeOutSeconds = 0.15,
	},
	HitWeak = {
		Id = "rbxassetid://74041775202019",
		SourceFile = "misc/touching_something",
		Category = "SFX",
		Volume = 0.38,
		Pitch = 0.82,
		PitchVariance = 0.05,
		RollOffMin = 6,
		RollOffMax = 50,
		Cooldown = 0.06,
		MaxVoices = 2,
		MaxDuration = 0.35,
		FadeOutSeconds = 0.08,
	},
	HitSkill = {
		Id = "rbxassetid://133193041768155",
		SourceFile = "explosions/scorch_like_explosion",
		Category = "SFX",
		Volume = 0.90,
		Pitch = 1.0,
		PitchVariance = 0.04,
		RollOffMin = 16,
		RollOffMax = 110,
		Cooldown = 0.08,
		MaxDuration = 1.5,
		FadeOutSeconds = 0.25,
	},
	HitIncoming = {
		Id = "rbxassetid://101232234433592",
		SourceFile = "abilities/big_punch",
		Category = "SFX",
		Volume = 0.85,
		Pitch = 0.85,
		PitchVariance = 0.05,
		RollOffMin = 10,
		RollOffMax = 80,
		Cooldown = 0.06,
		MaxDuration = 0.9,
		FadeOutSeconds = 0.15,
	},
	Heal = {
		Id = "rbxassetid://4612374036",
		SourceFile = "abilities/healing_magic",
		Variants = { "abilities/healing_magic", "abilities/magic_heal" },
		Category = "SFX",
		Volume = 0.72,
		Pitch = 1.0,
		PitchVariance = 0.05,
		RollOffMin = 10,
		RollOffMax = 75,
		Cooldown = 0.12,
		MaxDuration = 1.8,
		FadeOutSeconds = 0.3,
	},
	BarrierApplied = {
		Id = "rbxassetid://73774648241042",
		SourceFile = "abilities/ability_enchanment_2",
		Category = "SFX",
		Volume = 0.68,
		Pitch = 1.12,
		PitchVariance = 0.03,
		RollOffMin = 10,
		RollOffMax = 75,
		Cooldown = 0.1,
		MaxDuration = 1.4,
		FadeOutSeconds = 0.25,
	},

	-- =========================================================================
	-- WEAPONS & HERO ARCHETYPE ACTIONS
	-- =========================================================================
	SlashSword = {
		Id = "rbxassetid://137628815514180",
		SourceFile = "weapons/sword_cut_1",
		Variants = {
			"weapons/sword_cut_1",
			"weapons/sword_cut_2",
			"weapons/sword_cut_3",
			"weapons/sword_cut_4",
			"weapons/sword_cut_5",
		},
		Category = "SFX",
		Volume = 0.65,
		Pitch = 1.0,
		PitchVariance = 0.08,
		RollOffMin = 8,
		RollOffMax = 65,
		Cooldown = 0.05,
		MaxVoices = 3,
		MaxDuration = 0.85,
		FadeOutSeconds = 0.15,
	},
	SlashDagger = {
		Id = "rbxassetid://5789211405",
		SourceFile = "weapons/sword_cut_2",
		Variants = { "weapons/sword_cut_2", "weapons/sword_cut_3", "weapons/sword_cut_4" },
		Category = "SFX",
		Volume = 0.52,
		Pitch = 1.24,
		PitchVariance = 0.09,
		RollOffMin = 6,
		RollOffMax = 55,
		Cooldown = 0.04,
		MaxVoices = 3,
		MaxDuration = 0.65,
		FadeOutSeconds = 0.12,
	},
	KatanaUnsheath = {
		Id = "",
		SourceFile = "weapons/katana_unsheath",
		Category = "SFX",
		Volume = 0.68,
		Pitch = 1.02,
		PitchVariance = 0.04,
		RollOffMin = 10,
		RollOffMax = 70,
		Cooldown = 0.08,
		MaxDuration = 1.0,
		FadeOutSeconds = 0.15,
	},
	SwordUnsheath = {
		Id = "",
		SourceFile = "weapons/sword_unsheath",
		Category = "SFX",
		Volume = 0.66,
		Pitch = 1.0,
		PitchVariance = 0.04,
		RollOffMin = 10,
		RollOffMax = 70,
		Cooldown = 0.08,
		MaxDuration = 1.0,
		FadeOutSeconds = 0.15,
	},
	-- A boss telegraph stops following its target (COMBAT_IMPLEMENTATION_PLAN.md Step 5): a bright, short "shing" that
	-- says "move now". Loud and far-reaching so it cuts through the boss fight.
	TelegraphLock = {
		Id = "",
		SourceFile = "weapons/sword_unsheath",
		Category = "SFX",
		Volume = 0.9,
		Pitch = 1.25,
		RollOffMin = 30,
		RollOffMax = 160,
		Cooldown = 0.1,
		MaxDuration = 0.45,
		FadeOutSeconds = 0.1,
	},
	BowDraw = {
		Id = "rbxassetid://9113161553",
		SourceFile = "weapons/hitting_air",
		Category = "SFX",
		Volume = 0.52,
		Pitch = 1.15,
		PitchVariance = 0.05,
		RollOffMin = 8,
		RollOffMax = 55,
		Cooldown = 0.06,
		MaxDuration = 0.7,
		FadeOutSeconds = 0.12,
	},
	BowRelease = {
		Id = "rbxassetid://9113161406",
		SourceFile = "weapons/kunai_or_projecctile_throw",
		Category = "SFX",
		Volume = 0.68,
		Pitch = 1.02,
		PitchVariance = 0.07,
		RollOffMin = 10,
		RollOffMax = 70,
		Cooldown = 0.05,
		MaxDuration = 0.9,
		FadeOutSeconds = 0.15,
	},
	KunaiThrow = {
		Id = "",
		SourceFile = "weapons/kunai_or_projecctile_throw",
		Category = "SFX",
		Volume = 0.64,
		Pitch = 1.08,
		PitchVariance = 0.08,
		RollOffMin = 8,
		RollOffMax = 65,
		Cooldown = 0.05,
		MaxDuration = 0.9,
		FadeOutSeconds = 0.15,
	},
	AirWhoosh = {
		Id = "",
		SourceFile = "weapons/hitting_air",
		Category = "SFX",
		Volume = 0.55,
		Pitch = 1.0,
		PitchVariance = 0.08,
		RollOffMin = 8,
		RollOffMax = 65,
		Cooldown = 0.06,
		MaxDuration = 0.75,
		FadeOutSeconds = 0.12,
	},
	WhirlwindSpin = {
		Id = "",
		SourceFile = "weapons/spinning_a_big_weapon",
		Category = "SFX",
		Volume = 0.74,
		Pitch = 1.0,
		PitchVariance = 0.05,
		RollOffMin = 12,
		RollOffMax = 85,
		Cooldown = 0.1,
		MaxDuration = 1.5,
		FadeOutSeconds = 0.25,
	},
	WhipCrack = {
		Id = "",
		SourceFile = "weapons/whip",
		Category = "SFX",
		Volume = 0.68,
		Pitch = 1.0,
		PitchVariance = 0.07,
		RollOffMin = 10,
		RollOffMax = 75,
		Cooldown = 0.06,
		MaxDuration = 0.9,
		FadeOutSeconds = 0.15,
	},
	GunShotCannon = {
		Id = "",
		SourceFile = "weapons/gun_shot",
		Category = "SFX",
		Volume = 0.76,
		Pitch = 0.95,
		PitchVariance = 0.06,
		RollOffMin = 12,
		RollOffMax = 90,
		Cooldown = 0.06,
		MaxDuration = 0.95,
		FadeOutSeconds = 0.15,
	},
	ArcaneBoltPew = {
		Id = "",
		SourceFile = "weapons/pew_pew",
		Category = "SFX",
		Volume = 0.56,
		Pitch = 1.05,
		PitchVariance = 0.08,
		RollOffMin = 8,
		RollOffMax = 65,
		Cooldown = 0.05,
		MaxDuration = 0.7,
		FadeOutSeconds = 0.12,
	},
	AstralLaserBurst = {
		Id = "",
		SourceFile = "weapons/laser_shots",
		Category = "SFX",
		Volume = 0.68,
		Pitch = 1.0,
		PitchVariance = 0.05,
		RollOffMin = 12,
		RollOffMax = 85,
		Cooldown = 0.08,
		MaxDuration = 1.3,
		FadeOutSeconds = 0.2,
	},
	RailBeamPierce = {
		Id = "",
		SourceFile = "weapons/laser_beam_shots",
		Category = "SFX",
		Volume = 0.78,
		Pitch = 1.0,
		PitchVariance = 0.04,
		RollOffMin = 14,
		RollOffMax = 95,
		Cooldown = 0.1,
		MaxDuration = 1.5,
		FadeOutSeconds = 0.25,
	},
	BarrageVolley = {
		Id = "",
		SourceFile = "weapons/rapid_gunfire",
		Category = "SFX",
		Volume = 0.72,
		Pitch = 1.0,
		PitchVariance = 0.06,
		RollOffMin = 12,
		RollOffMax = 90,
		Cooldown = 0.1,
		MaxDuration = 1.4,
		FadeOutSeconds = 0.2,
	},
	HammerImpact = {
		Id = "rbxassetid://79476956608476",
		SourceFile = "physical/heavy_hero_landing",
		Category = "SFX",
		Volume = 0.82,
		Pitch = 0.88,
		PitchVariance = 0.05,
		RollOffMin = 12,
		RollOffMax = 85,
		Cooldown = 0.08,
		MaxDuration = 1.3,
		FadeOutSeconds = 0.25,
	},
	MagicSpark = {
		Id = "rbxassetid://133193041768155",
		SourceFile = "abilities/magic_wand",
		Category = "SFX",
		Volume = 0.62,
		Pitch = 1.08,
		PitchVariance = 0.07,
		RollOffMin = 8,
		RollOffMax = 70,
		Cooldown = 0.06,
		MaxDuration = 1.2,
		FadeOutSeconds = 0.2,
	},
	LightningArc = {
		Id = "rbxassetid://133193041768155",
		SourceFile = "abilities/electric_discharge",
		Category = "SFX",
		Volume = 0.76,
		Pitch = 1.12,
		PitchVariance = 0.06,
		RollOffMin = 12,
		RollOffMax = 85,
		Cooldown = 0.08,
		MaxDuration = 1.3,
		FadeOutSeconds = 0.2,
	},

	-- =========================================================================
	-- ARCHETYPE ATTACK SFX (6 Archetypes x 3 Tiers: Basic / Special / Skill)
	-- Custom synthesized cues rendered by tools/generate_archetype_attack_sfx.py
	-- into assets/audio/archetype_attacks/<archetype>_<tier>.wav and uploaded as
	-- Roblox Audio assets (mapped in assets/audio/archetype_attacks/sound_ids.json).
	-- =========================================================================

	-- Vanguard (Sword & Shield): Shield Strike / Shield Bash / Fortress Aegis
	VanguardBasic = {
		-- assets/audio/archetype_attacks/vanguard_basic.wav
		Id = "rbxassetid://87636401677218",
		Category = "SFX",
		Volume = 0.66,
		Pitch = 1.0,
		PitchVariance = 0.06,
		RollOffMin = 8,
		RollOffMax = 65,
		Cooldown = 0.05,
		MaxVoices = 3,
		MaxDuration = 0.55,
		FadeOutSeconds = 0.08,
	},
	VanguardSpecial = {
		-- assets/audio/archetype_attacks/vanguard_special.wav
		Id = "rbxassetid://136356643691190",
		Category = "SFX",
		Volume = 0.78,
		Pitch = 1.0,
		PitchVariance = 0.05,
		RollOffMin = 12,
		RollOffMax = 80,
		Cooldown = 0.08,
		MaxVoices = 3,
		MaxDuration = 0.9,
		FadeOutSeconds = 0.12,
	},
	VanguardSkill = {
		-- assets/audio/archetype_attacks/vanguard_skill.wav
		Id = "rbxassetid://112655492218282",
		Category = "SFX",
		Volume = 0.88,
		Pitch = 1.0,
		PitchVariance = 0.02,
		RollOffMin = 16,
		RollOffMax = 105,
		Cooldown = 0.15,
		MaxDuration = 1.95,
		FadeOutSeconds = 0.2,
	},

	-- Striker (Daggers): Twin Slash / Flurry Cross / Blade Tempest
	StrikerBasic = {
		-- assets/audio/archetype_attacks/striker_basic.wav
		Id = "rbxassetid://125821164060500",
		Category = "SFX",
		Volume = 0.58,
		Pitch = 1.0,
		PitchVariance = 0.07,
		RollOffMin = 6,
		RollOffMax = 55,
		Cooldown = 0.04,
		MaxVoices = 3,
		MaxDuration = 0.45,
		FadeOutSeconds = 0.06,
	},
	StrikerSpecial = {
		-- assets/audio/archetype_attacks/striker_special.wav
		Id = "rbxassetid://114455623394848",
		Category = "SFX",
		Volume = 0.74,
		Pitch = 1.0,
		PitchVariance = 0.05,
		RollOffMin = 10,
		RollOffMax = 75,
		Cooldown = 0.06,
		MaxVoices = 3,
		MaxDuration = 0.75,
		FadeOutSeconds = 0.1,
	},
	StrikerSkill = {
		-- assets/audio/archetype_attacks/striker_skill.wav
		Id = "rbxassetid://96080183987139",
		Category = "SFX",
		Volume = 0.88,
		Pitch = 1.0,
		PitchVariance = 0.03,
		RollOffMin = 15,
		RollOffMax = 100,
		Cooldown = 0.15,
		MaxDuration = 1.7,
		FadeOutSeconds = 0.2,
	},

	-- Marksman (Bow): Precision Shot / Piercing Volley / Rain of Arrows
	MarksmanBasic = {
		-- assets/audio/archetype_attacks/marksman_basic.wav
		Id = "rbxassetid://124098971658169",
		Category = "SFX",
		Volume = 0.64,
		Pitch = 1.0,
		PitchVariance = 0.06,
		RollOffMin = 10,
		RollOffMax = 70,
		Cooldown = 0.05,
		MaxVoices = 3,
		MaxDuration = 0.5,
		FadeOutSeconds = 0.08,
	},
	MarksmanSpecial = {
		-- assets/audio/archetype_attacks/marksman_special.wav
		Id = "rbxassetid://130346655361227",
		Category = "SFX",
		Volume = 0.76,
		Pitch = 1.0,
		PitchVariance = 0.05,
		RollOffMin = 12,
		RollOffMax = 85,
		Cooldown = 0.08,
		MaxVoices = 3,
		MaxDuration = 0.95,
		FadeOutSeconds = 0.12,
	},
	MarksmanSkill = {
		-- assets/audio/archetype_attacks/marksman_skill.wav
		Id = "rbxassetid://82752537679302",
		Category = "SFX",
		Volume = 0.88,
		Pitch = 1.0,
		PitchVariance = 0.02,
		RollOffMin = 16,
		RollOffMax = 110,
		Cooldown = 0.15,
		MaxDuration = 2.02,
		FadeOutSeconds = 0.2,
	},

	-- Berserker (Greataxe): Greataxe Cleave / Seismic Slam / Crystalline Cataclysm
	BerserkerBasic = {
		-- assets/audio/archetype_attacks/berserker_basic.wav
		Id = "rbxassetid://79129589835167",
		Category = "SFX",
		Volume = 0.70,
		Pitch = 1.0,
		PitchVariance = 0.06,
		RollOffMin = 10,
		RollOffMax = 75,
		Cooldown = 0.06,
		MaxVoices = 3,
		MaxDuration = 0.65,
		FadeOutSeconds = 0.1,
	},
	BerserkerSpecial = {
		-- assets/audio/archetype_attacks/berserker_special.wav
		Id = "rbxassetid://107023515684171",
		Category = "SFX",
		Volume = 0.82,
		Pitch = 1.0,
		PitchVariance = 0.04,
		RollOffMin = 14,
		RollOffMax = 95,
		Cooldown = 0.08,
		MaxVoices = 3,
		MaxDuration = 1.2,
		FadeOutSeconds = 0.15,
	},
	BerserkerSkill = {
		-- assets/audio/archetype_attacks/berserker_skill.wav
		Id = "rbxassetid://78465094159254",
		Category = "SFX",
		Volume = 0.92,
		Pitch = 1.0,
		PitchVariance = 0.02,
		RollOffMin = 20,
		RollOffMax = 120,
		Cooldown = 0.18,
		MaxDuration = 2.05,
		FadeOutSeconds = 0.22,
	},

	-- Healer (Tome): Holy Bolt / Radiant Pulse / Sanctuary Miracle
	HealerBasic = {
		-- assets/audio/archetype_attacks/healer_basic.wav
		Id = "rbxassetid://116624707257593",
		Category = "SFX",
		Volume = 0.60,
		Pitch = 1.0,
		PitchVariance = 0.05,
		RollOffMin = 8,
		RollOffMax = 65,
		Cooldown = 0.06,
		MaxVoices = 3,
		MaxDuration = 0.58,
		FadeOutSeconds = 0.1,
	},
	HealerSpecial = {
		-- assets/audio/archetype_attacks/healer_special.wav
		Id = "rbxassetid://98331753649692",
		Category = "SFX",
		Volume = 0.74,
		Pitch = 1.0,
		PitchVariance = 0.03,
		RollOffMin = 12,
		RollOffMax = 80,
		Cooldown = 0.1,
		MaxVoices = 3,
		MaxDuration = 1.08,
		FadeOutSeconds = 0.16,
	},
	HealerSkill = {
		-- assets/audio/archetype_attacks/healer_skill.wav
		Id = "rbxassetid://95390579010257",
		Category = "SFX",
		Volume = 0.88,
		Pitch = 1.0,
		PitchVariance = 0.02,
		RollOffMin = 18,
		RollOffMax = 115,
		Cooldown = 0.2,
		MaxDuration = 2.25,
		FadeOutSeconds = 0.25,
	},

	-- Scholar (Staff): Arcane Spark / Chain Lightning / Supernova Cataclysm
	ScholarBasic = {
		-- assets/audio/archetype_attacks/scholar_basic.wav
		Id = "rbxassetid://136163627684695",
		Category = "SFX",
		Volume = 0.64,
		Pitch = 1.0,
		PitchVariance = 0.06,
		RollOffMin = 8,
		RollOffMax = 70,
		Cooldown = 0.06,
		MaxVoices = 3,
		MaxDuration = 0.55,
		FadeOutSeconds = 0.08,
	},
	ScholarSpecial = {
		-- assets/audio/archetype_attacks/scholar_special.wav
		Id = "rbxassetid://74573875251279",
		Category = "SFX",
		Volume = 0.78,
		Pitch = 1.0,
		PitchVariance = 0.04,
		RollOffMin = 12,
		RollOffMax = 90,
		Cooldown = 0.08,
		MaxVoices = 3,
		MaxDuration = 1.1,
		FadeOutSeconds = 0.15,
	},
	ScholarSkill = {
		-- assets/audio/archetype_attacks/scholar_skill.wav
		Id = "rbxassetid://93628241975419",
		Category = "SFX",
		Volume = 0.94,
		Pitch = 1.0,
		PitchVariance = 0.02,
		RollOffMin = 20,
		RollOffMax = 130,
		Cooldown = 0.22,
		MaxDuration = 2.4,
		FadeOutSeconds = 0.25,
	},

	-- =========================================================================
	-- SIGNATURE ULTIMATES, SPELLS & COMBOS
	-- =========================================================================
	AbilityActivation = {
		Id = "",
		SourceFile = "abilities/ability_activation_1",
		Category = "SFX",
		Volume = 0.70,
		Pitch = 1.0,
		PitchVariance = 0.04,
		RollOffMin = 12,
		RollOffMax = 85,
		Cooldown = 0.08,
		MaxDuration = 1.2,
		FadeOutSeconds = 0.2,
	},
	AuraPowerUp = {
		Id = "",
		SourceFile = "abilities/dbz_like_power",
		Category = "SFX",
		Volume = 0.78,
		Pitch = 1.0,
		PitchVariance = 0.04,
		RollOffMin = 14,
		RollOffMax = 95,
		Cooldown = 0.12,
		MaxDuration = 1.6,
		FadeOutSeconds = 0.25,
	},
	BeamChargeBlast = {
		Id = "",
		SourceFile = "abilities/charge_blast",
		Category = "SFX",
		Volume = 0.84,
		Pitch = 1.0,
		PitchVariance = 0.03,
		RollOffMin = 16,
		RollOffMax = 110,
		Cooldown = 0.1,
		MaxDuration = 1.8,
		FadeOutSeconds = 0.25,
	},
	ShadowStepTechnique = {
		Id = "",
		SourceFile = "abilities/ninja_technique",
		Category = "SFX",
		Volume = 0.76,
		Pitch = 1.0,
		PitchVariance = 0.04,
		RollOffMin = 14,
		RollOffMax = 95,
		Cooldown = 0.12,
		MaxDuration = 1.8,
		FadeOutSeconds = 0.25,
	},
	EyeFocusTrigger = {
		Id = "",
		SourceFile = "abilities/mechanical_sharingan",
		Category = "SFX",
		Volume = 0.75,
		Pitch = 1.0,
		PitchVariance = 0.03,
		RollOffMin = 14,
		RollOffMax = 95,
		Cooldown = 0.12,
		MaxDuration = 1.5,
		FadeOutSeconds = 0.25,
	},
	BlinkVanish = {
		Id = "",
		SourceFile = "abilities/vanish",
		Category = "SFX",
		Volume = 0.65,
		Pitch = 1.05,
		PitchVariance = 0.06,
		RollOffMin = 10,
		RollOffMax = 75,
		Cooldown = 0.08,
		MaxDuration = 0.85,
		FadeOutSeconds = 0.12,
	},
	ManaFlowLoop = {
		Id = "",
		SourceFile = "abilities/magic_flow",
		Category = "SFX",
		Volume = 0.62,
		Pitch = 1.0,
		PitchVariance = 0.04,
		RollOffMin = 12,
		RollOffMax = 80,
		Cooldown = 0.15,
		MaxDuration = 2.0,
		FadeOutSeconds = 0.3,
	},
	TeleportWarp = {
		Id = "",
		SourceFile = "abilities/anime_teleport",
		Category = "SFX",
		Volume = 0.75,
		Pitch = 1.0,
		PitchVariance = 0.04,
		RollOffMin = 14,
		RollOffMax = 95,
		Cooldown = 0.1,
		MaxDuration = 1.4,
		FadeOutSeconds = 0.25,
	},
	LightChimeSparkle = {
		Id = "",
		SourceFile = "misc/cupid",
		Category = "SFX",
		Volume = 0.58,
		Pitch = 1.05,
		PitchVariance = 0.06,
		RollOffMin = 10,
		RollOffMax = 75,
		Cooldown = 0.08,
		MaxDuration = 1.1,
		FadeOutSeconds = 0.2,
	},
	HeroDashJump = {
		Id = "",
		SourceFile = "misc/jump_sound",
		Category = "SFX",
		Volume = 0.52,
		Pitch = 1.05,
		PitchVariance = 0.08,
		RollOffMin = 8,
		RollOffMax = 60,
		Cooldown = 0.08,
		MaxDuration = 0.7,
		FadeOutSeconds = 0.12,
	},
	HeroSpawnLanding = {
		Id = "",
		SourceFile = "misc/hero_landing",
		Category = "SFX",
		Volume = 0.62,
		Pitch = 1.0,
		PitchVariance = 0.05,
		RollOffMin = 12,
		RollOffMax = 80,
		Cooldown = 0.25,
		MaxDuration = 1.3,
		FadeOutSeconds = 0.25,
	},
	FortressAegis = {
		Id = "rbxassetid://9120675895",
		SourceFile = "abilities/ability_enchanment_2",
		Category = "SFX",
		Volume = 0.85,
		Pitch = 0.94,
		RollOffMin = 15,
		RollOffMax = 100,
		Cooldown = 0.15,
		MaxDuration = 1.9,
		FadeOutSeconds = 0.3,
	},
	TwinBladeTempest = {
		Id = "rbxassetid://137628815514180",
		SourceFile = "physical/six_strike_combo",
		Category = "SFX",
		Volume = 0.85,
		Pitch = 1.12,
		RollOffMin = 15,
		RollOffMax = 95,
		Cooldown = 0.15,
		MaxDuration = 1.8,
		FadeOutSeconds = 0.3,
	},
	FlurryEightStrikes = {
		Id = "",
		SourceFile = "physical/8_strikes",
		Category = "SFX",
		Volume = 0.84,
		Pitch = 1.05,
		RollOffMin = 15,
		RollOffMax = 95,
		Cooldown = 0.15,
		MaxDuration = 1.8,
		FadeOutSeconds = 0.25,
	},
	HeavyFlurryBarrage = {
		Id = "",
		SourceFile = "physical/flurry_of_fists_in_slow_pace",
		Category = "SFX",
		Volume = 0.86,
		Pitch = 1.0,
		RollOffMin = 16,
		RollOffMax = 105,
		Cooldown = 0.2,
		MaxDuration = 2.0,
		FadeOutSeconds = 0.3,
	},
	SeismicCataclysm = {
		Id = "rbxassetid://133193041768155",
		SourceFile = "physical/heavy_hero_landing",
		Category = "SFX",
		Volume = 0.92,
		Pitch = 0.82,
		RollOffMin = 20,
		RollOffMax = 120,
		Cooldown = 0.2,
		MaxDuration = 2.0,
		FadeOutSeconds = 0.3,
	},
	SupernovaCataclysm = {
		Id = "rbxassetid://133193041768155",
		SourceFile = "explosions/dense_power_and_then_explosion",
		Category = "SFX",
		Volume = 0.95,
		Pitch = 0.95,
		RollOffMin = 20,
		RollOffMax = 130,
		Cooldown = 0.25,
		MaxDuration = 2.6,
		FadeOutSeconds = 0.4,
	},
	SanctuaryMiracle = {
		Id = "rbxassetid://4612374036",
		SourceFile = "abilities/healing_magic",
		Category = "SFX",
		Volume = 0.88,
		Pitch = 0.98,
		RollOffMin = 18,
		RollOffMax = 110,
		Cooldown = 0.2,
		MaxDuration = 2.2,
		FadeOutSeconds = 0.35,
	},
	LargeExplosion = {
		Id = "",
		SourceFile = "explosions/large_explosion",
		Category = "SFX",
		Volume = 0.88,
		Pitch = 0.98,
		PitchVariance = 0.05,
		RollOffMin = 18,
		RollOffMax = 120,
		Cooldown = 0.12,
		MaxDuration = 2.2,
		FadeOutSeconds = 0.3,
	},
	ExplosiveWaveShock = {
		Id = "",
		SourceFile = "explosions/explosive_waves",
		Category = "SFX",
		Volume = 0.86,
		Pitch = 1.0,
		RollOffMin = 18,
		RollOffMax = 120,
		Cooldown = 0.15,
		MaxDuration = 2.2,
		FadeOutSeconds = 0.35,
	},
	AbyssalNukeDetonation = {
		Id = "",
		SourceFile = "explosions/nuke_explosion",
		Category = "SFX",
		Volume = 0.95,
		Pitch = 0.95,
		RollOffMin = 25,
		RollOffMax = 150,
		Cooldown = 0.2,
		MaxDuration = 2.8,
		FadeOutSeconds = 0.45,
	},
	VoidBeamDetonation = {
		Id = "",
		SourceFile = "explosions/laser_canon_like_explosion",
		Category = "SFX",
		Volume = 0.85,
		Pitch = 1.0,
		RollOffMin = 16,
		RollOffMax = 110,
		Cooldown = 0.12,
		MaxDuration = 1.8,
		FadeOutSeconds = 0.3,
	},
	SilenceDisruptPulse = {
		Id = "",
		SourceFile = "explosions/emp_1",
		Category = "SFX",
		Volume = 0.82,
		Pitch = 1.0,
		RollOffMin = 18,
		RollOffMax = 120,
		Cooldown = 0.15,
		MaxDuration = 1.6,
		FadeOutSeconds = 0.25,
	},
	MirrorShatterEmp = {
		Id = "",
		SourceFile = "explosions/emp_2",
		Category = "SFX",
		Volume = 0.80,
		Pitch = 1.05,
		PitchVariance = 0.05,
		RollOffMin = 14,
		RollOffMax = 100,
		Cooldown = 0.12,
		MaxDuration = 1.8,
		FadeOutSeconds = 0.3,
	},
	MarkDetonation = {
		Id = "",
		SourceFile = "explosions/remote_detonation",
		Variants = {
			"explosions/remote_detonation",
			"explosions/remote_detonation_2",
			"explosions/remote_detonation_3",
		},
		Category = "SFX",
		Volume = 0.78,
		Pitch = 1.02,
		PitchVariance = 0.06,
		RollOffMin = 12,
		RollOffMax = 90,
		Cooldown = 0.08,
		MaxDuration = 1.4,
		FadeOutSeconds = 0.25,
	},
	EnergyBuildupExplosion = {
		Id = "",
		SourceFile = "explosions/energy_buildup_and_then_explosion",
		Category = "SFX",
		Volume = 0.88,
		Pitch = 1.0,
		RollOffMin = 20,
		RollOffMax = 135,
		Cooldown = 0.2,
		TimeOffset = 1.5,
		MaxDuration = 3.0,
		FadeOutSeconds = 0.4,
	},

	-- =========================================================================
	-- TACTICAL WHISTLES (MASTER COMMANDS)
	-- =========================================================================
	WhistleOverdrive = {
		Id = "rbxassetid://9120675895",
		Category = "SFX",
		Volume = 0.85,
		Pitch = 1.25,
		PitchVariance = 0.03,
	},
	WhistleRecall = {
		Id = "rbxassetid://9120675895",
		Category = "SFX",
		Volume = 0.90,
		Pitch = 1.15,
		PitchVariance = 0.03,
	},

	-- =========================================================================
	-- ENEMIES, BOSSES, KILL EFFECTS & ROOM CONQUEST
	-- =========================================================================
	MobDeath = {
		Id = "rbxassetid://112471373203098",
		SourceFile = "abilities/vanish",
		Category = "SFX",
		Volume = 0.65,
		Pitch = 1.08,
		PitchVariance = 0.09,
		RollOffMin = 10,
		RollOffMax = 75,
		Cooldown = 0.06,
		MaxVoices = 3,
		MaxDuration = 0.9,
		FadeOutSeconds = 0.15,
	},
	EliteDeath = {
		Id = "rbxassetid://133193041768155",
		SourceFile = "explosions/laser_canon_like_explosion",
		Category = "SFX",
		Volume = 0.82,
		Pitch = 0.9,
		RollOffMin = 15,
		RollOffMax = 95,
		Cooldown = 0.1,
		MaxDuration = 1.8,
		FadeOutSeconds = 0.3,
	},
	BossDefeat = {
		Id = "rbxassetid://133193041768155",
		SourceFile = "explosions/large_explosion",
		Category = "SFX",
		Volume = 0.95,
		Pitch = 0.85,
		RollOffMin = 25,
		RollOffMax = 150,
		Cooldown = 0.3,
		MaxDuration = 2.5,
		FadeOutSeconds = 0.4,
	},
	BossAwakenRoar = {
		Id = "",
		SourceFile = "animals_monsters/monster_roar",
		Variants = { "animals_monsters/monster_roar", "misc/monster_roar" },
		Category = "SFX",
		Volume = 0.88,
		Pitch = 0.95,
		PitchVariance = 0.04,
		RollOffMin = 25,
		RollOffMax = 160,
		Cooldown = 0.5,
		MaxDuration = 2.4,
		FadeOutSeconds = 0.35,
	},
	BeastRoar = {
		Id = "",
		SourceFile = "animals_monsters/lion_roar",
		Category = "SFX",
		Volume = 0.78,
		Pitch = 1.0,
		PitchVariance = 0.06,
		RollOffMin = 14,
		RollOffMax = 95,
		Cooldown = 0.3,
		MaxDuration = 1.8,
		FadeOutSeconds = 0.3,
	},
	SlimeAttackSquish = {
		Id = "",
		SourceFile = "misc/slimy_monster",
		Category = "SFX",
		Volume = 0.64,
		Pitch = 1.0,
		PitchVariance = 0.08,
		RollOffMin = 10,
		RollOffMax = 70,
		Cooldown = 0.15,
		MaxDuration = 1.2,
		FadeOutSeconds = 0.2,
	},
	ConstructArmSwing = {
		Id = "",
		SourceFile = "mecha/mecha_arm",
		Category = "SFX",
		Volume = 0.68,
		Pitch = 1.0,
		PitchVariance = 0.06,
		RollOffMin = 10,
		RollOffMax = 75,
		Cooldown = 0.1,
		MaxDuration = 1.0,
		FadeOutSeconds = 0.15,
	},
	ConstructMoveStep = {
		Id = "",
		SourceFile = "mecha/mecha_moving",
		Category = "SFX",
		Volume = 0.48,
		Pitch = 1.0,
		PitchVariance = 0.06,
		RollOffMin = 10,
		RollOffMax = 70,
		Cooldown = 0.45,
		MaxDuration = 1.2,
		FadeOutSeconds = 0.2,
	},
	ColossusFootsteps = {
		Id = "",
		SourceFile = "mecha/mecha_marching",
		Category = "SFX",
		Volume = 0.68,
		Pitch = 0.92,
		PitchVariance = 0.04,
		RollOffMin = 18,
		RollOffMax = 120,
		Cooldown = 0.7,
		MaxDuration = 1.6,
		FadeOutSeconds = 0.25,
	},
	ConstructHoverHum = {
		Id = "",
		SourceFile = "mecha/mecha_flying",
		Category = "SFX",
		Volume = 0.50,
		Pitch = 1.0,
		RollOffMin = 12,
		RollOffMax = 80,
		Cooldown = 0.6,
		MaxDuration = 1.5,
		FadeOutSeconds = 0.25,
	},
	ConstructAwaken = {
		Id = "",
		SourceFile = "mecha/mecha_startup_2",
		Variants = { "mecha/mecha_startup", "mecha/mecha_startup_2" },
		Category = "SFX",
		Volume = 0.75,
		Pitch = 1.0,
		RollOffMin = 14,
		RollOffMax = 95,
		Cooldown = 0.4,
		MaxDuration = 2.0,
		FadeOutSeconds = 0.3,
	},
	ConstructStagger = {
		Id = "",
		SourceFile = "mecha/glitch_malfunction",
		Category = "SFX",
		Volume = 0.68,
		Pitch = 1.0,
		PitchVariance = 0.05,
		RollOffMin = 10,
		RollOffMax = 75,
		Cooldown = 0.2,
		MaxDuration = 1.1,
		FadeOutSeconds = 0.2,
	},
	ConstructDeath = {
		Id = "",
		SourceFile = "mecha/broken_robot_sounds",
		Variants = {
			"mecha/broken_robot_sounds",
			"mecha/malfunctioning_mecha",
			"mecha/mecha_malfunction",
			"mecha/mini_mecha_malfunctioning",
			"mecha/mecha_broken_slightly",
		},
		Category = "SFX",
		Volume = 0.74,
		Pitch = 1.0,
		PitchVariance = 0.06,
		RollOffMin = 12,
		RollOffMax = 90,
		Cooldown = 0.12,
		MaxDuration = 1.8,
		FadeOutSeconds = 0.3,
	},
	WolfHowlStinger = {
		Id = "",
		SourceFile = "animals_monsters/wolf_howling",
		Category = "SFX",
		Volume = 0.55,
		Pitch = 1.0,
		Cooldown = 4.0,
		MaxDuration = 2.4,
		FadeOutSeconds = 0.4,
	},
	CrowsOmenStinger = {
		Id = "",
		SourceFile = "animals_monsters/crows_cawing",
		Category = "SFX",
		Volume = 0.52,
		Pitch = 1.0,
		Cooldown = 4.0,
		MaxDuration = 2.4,
		FadeOutSeconds = 0.4,
	},
	HeroDowned = {
		Id = "rbxassetid://6655787968",
		SourceFile = "misc/heavy_heartbeat",
		Category = "SFX",
		Volume = 0.90,
		Pitch = 0.95,
		Cooldown = 0.25,
		MaxDuration = 1.8,
		FadeOutSeconds = 0.3,
	},
	LowHpHeartbeat = {
		Id = "",
		SourceFile = "misc/heartbeat_1",
		Category = "SFX",
		Volume = 0.55,
		Pitch = 1.0,
		Cooldown = 1.8,
		MaxDuration = 1.6,
		FadeOutSeconds = 0.25,
	},
	LowHpHeartbeatUrgent = {
		Id = "",
		SourceFile = "misc/heartbeat_2",
		Category = "SFX",
		Volume = 0.65,
		Pitch = 1.05,
		Cooldown = 1.4,
		MaxDuration = 1.6,
		FadeOutSeconds = 0.25,
	},
	WyrmheartPulse = {
		Id = "",
		SourceFile = "misc/heavy_heartbeat",
		Category = "SFX",
		Volume = 0.45,
		Pitch = 1.05,
		RollOffMin = 8,
		RollOffMax = 55,
		Cooldown = 1.0,
		MaxDuration = 1.1,
		FadeOutSeconds = 0.2,
	},
	SquadWipe = {
		Id = "rbxassetid://139892036682632",
		SourceFile = "explosions/nuke_explosion",
		Category = "SFX",
		Volume = 0.90,
		Pitch = 0.88,
		MaxDuration = 2.8,
		FadeOutSeconds = 0.5,
	},
	RoomClearChime = {
		Id = "rbxassetid://4612374036",
		SourceFile = "menu_sounds/level_clear_sound",
		Category = "SFX",
		Volume = 0.80,
		Pitch = 1.08,
		MaxDuration = 2.8,
		FadeOutSeconds = 0.3,
	},

	-- =========================================================================
	-- TEMPORAL, MIRROR, GLITCH & FACILITIES
	-- =========================================================================
	ChronoParadoxGlitch = {
		Id = "",
		SourceFile = "glitch/audio_glitching",
		Category = "SFX",
		Volume = 0.72,
		Pitch = 1.0,
		PitchVariance = 0.05,
		RollOffMin = 12,
		RollOffMax = 85,
		Cooldown = 0.12,
		MaxDuration = 1.6,
		FadeOutSeconds = 0.25,
	},
	DimensionalShiftGlitch = {
		Id = "",
		SourceFile = "glitch/glitch_transition",
		Category = "SFX",
		Volume = 0.70,
		Pitch = 1.0,
		PitchVariance = 0.05,
		RollOffMin = 12,
		RollOffMax = 85,
		Cooldown = 0.15,
		MaxDuration = 1.4,
		FadeOutSeconds = 0.25,
	},
	VaneChronoTick = {
		Id = "",
		SourceFile = "glitch/glitching_clock",
		Category = "SFX",
		Volume = 0.70,
		Pitch = 1.0,
		RollOffMin = 12,
		RollOffMax = 85,
		Cooldown = 0.15,
		MaxDuration = 1.6,
		FadeOutSeconds = 0.25,
	},
	ChronoEchoChime = {
		Id = "",
		SourceFile = "misc/anime_echo_clock",
		Category = "SFX",
		Volume = 0.72,
		Pitch = 1.0,
		RollOffMin = 14,
		RollOffMax = 95,
		Cooldown = 0.2,
		MaxDuration = 2.2,
		FadeOutSeconds = 0.35,
	},
	OldClockChime = {
		Id = "",
		SourceFile = "misc/anime_old_clock",
		Category = "SFX",
		Volume = 0.68,
		Pitch = 1.0,
		RollOffMin = 12,
		RollOffMax = 85,
		Cooldown = 0.2,
		MaxDuration = 1.8,
		FadeOutSeconds = 0.3,
	},
	TowerClockWindUp = {
		Id = "",
		SourceFile = "misc/anime_winding_clock",
		Category = "SFX",
		Volume = 0.70,
		Pitch = 1.0,
		RollOffMin = 14,
		RollOffMax = 95,
		Cooldown = 0.25,
		MaxDuration = 2.2,
		FadeOutSeconds = 0.35,
	},
	TimerCountdownTick = {
		Id = "",
		SourceFile = "misc/anime_clock_tick_1",
		Category = "SFX",
		Volume = 0.62,
		Pitch = 1.05,
		Cooldown = 0.4,
		MaxDuration = 0.85,
		FadeOutSeconds = 0.1,
	},
	BossTelegraphMachine = {
		Id = "",
		SourceFile = "glitch/villain_machine",
		Category = "SFX",
		Volume = 0.80,
		Pitch = 1.0,
		RollOffMin = 20,
		RollOffMax = 140,
		Cooldown = 0.2,
		MaxDuration = 1.5,
		FadeOutSeconds = 0.25,
	},
	SystemLogDataFeed = {
		Id = "",
		SourceFile = "glitch/glitching_printer",
		Category = "SFX",
		Volume = 0.55,
		Pitch = 1.0,
		Cooldown = 0.2,
		MaxDuration = 1.2,
		FadeOutSeconds = 0.2,
	},
	VoidRiftCrack = {
		Id = "",
		SourceFile = "misc/dimensional_crack",
		Category = "SFX",
		Volume = 0.82,
		Pitch = 1.0,
		RollOffMin = 16,
		RollOffMax = 115,
		Cooldown = 0.3,
		MaxDuration = 2.8,
		FadeOutSeconds = 0.45,
	},
	SynthesisDoorOpen = {
		Id = "",
		SourceFile = "mecha/mecha_startup",
		Category = "SFX",
		Volume = 0.72,
		Pitch = 1.0,
		RollOffMin = 12,
		RollOffMax = 80,
		Cooldown = 0.3,
		MaxDuration = 2.2,
		FadeOutSeconds = 0.35,
	},
	SynthesisDoorClose = {
		Id = "",
		SourceFile = "mecha/mecha_startup_2",
		Category = "SFX",
		Volume = 0.68,
		Pitch = 0.94,
		RollOffMin = 12,
		RollOffMax = 80,
		Cooldown = 0.3,
		MaxDuration = 1.8,
		FadeOutSeconds = 0.3,
	},
	ForgePowerUp = {
		Id = "",
		SourceFile = "mecha/machine_powerup",
		Category = "SFX",
		Volume = 0.72,
		Pitch = 1.0,
		RollOffMin = 12,
		RollOffMax = 80,
		Cooldown = 0.2,
		MaxDuration = 1.8,
		FadeOutSeconds = 0.3,
	},
	RiftMachinePowerUp = {
		Id = "",
		SourceFile = "mecha/machine_powerup_2",
		Category = "SFX",
		Volume = 0.76,
		Pitch = 1.0,
		RollOffMin = 14,
		RollOffMax = 90,
		Cooldown = 0.3,
		MaxDuration = 2.2,
		FadeOutSeconds = 0.35,
	},

	-- =========================================================================
	-- LOOT, EXTRACTION, EVENTS & PROGRESSION
	-- =========================================================================
	RelicDrop = {
		Id = "rbxassetid://73774648241042",
		SourceFile = "abilities/reveal_magic",
		Category = "SFX",
		Volume = 0.70,
		Pitch = 1.02,
		RollOffMin = 10,
		RollOffMax = 80,
		Cooldown = 0.1,
		MaxDuration = 1.6,
		FadeOutSeconds = 0.25,
	},
	RelicPickup = {
		Id = "rbxassetid://4612375051",
		SourceFile = "menu_sounds/anime_points_sound",
		Category = "SFX",
		Volume = 0.70,
		Pitch = 1.15,
		MaxDuration = 0.9,
		FadeOutSeconds = 0.1,
	},
	RelicExtractSuccess = {
		Id = "rbxassetid://4612374036",
		SourceFile = "menu_sounds/prize_sound",
		Category = "SFX",
		Volume = 0.88,
		Pitch = 1.05,
		MaxDuration = 2.4,
		FadeOutSeconds = 0.3,
	},
	RelicRevealMagic = {
		Id = "",
		SourceFile = "abilities/anime_enchantment",
		Category = "SFX",
		Volume = 0.78,
		Pitch = 1.0,
		MaxDuration = 2.0,
		FadeOutSeconds = 0.3,
	},
	BountyHorn = {
		Id = "rbxassetid://9120675895",
		SourceFile = "menu_sounds/chapter_reveal",
		Category = "SFX",
		Volume = 0.90,
		Pitch = 0.96,
		MaxDuration = 3.2,
		FadeOutSeconds = 0.4,
	},
	MysteryChestPop = {
		Id = "",
		SourceFile = "abilities/anime_surpise_box",
		Category = "SFX",
		Volume = 0.76,
		Pitch = 1.0,
		MaxDuration = 2.0,
		FadeOutSeconds = 0.25,
	},
	RaidAnnouncementChime = {
		Id = "",
		SourceFile = "menu_sounds/chapter_reveal",
		Category = "SFX",
		Volume = 0.82,
		Pitch = 1.0,
		MaxDuration = 3.5,
		FadeOutSeconds = 0.4,
	},
	BiomeBannerReveal = {
		Id = "",
		SourceFile = "menu_sounds/chapter_reveal",
		Category = "SFX",
		Volume = 0.78,
		Pitch = 1.0,
		Cooldown = 0.5,
		MaxDuration = 3.2,
		FadeOutSeconds = 0.4,
	},
	FloorTeleportTransition = {
		Id = "",
		SourceFile = "abilities/anime_teleport",
		Category = "SFX",
		Volume = 0.75,
		Pitch = 1.0,
		Cooldown = 0.3,
		MaxDuration = 1.8,
		FadeOutSeconds = 0.3,
	},
	HeroAscensionTransform = {
		Id = "",
		SourceFile = "abilities/magical_girl_transforms",
		Category = "SFX",
		Volume = 0.86,
		Pitch = 1.0,
		MaxDuration = 3.0,
		FadeOutSeconds = 0.4,
	},
	CoinClink = {
		Id = "rbxassetid://4612375051",
		SourceFile = "menu_sounds/anime_points_sound",
		Category = "SFX",
		Volume = 0.55,
		Pitch = 1.25,
		PitchVariance = 0.12,
		Cooldown = 0.05,
		MaxVoices = 3,
		MaxDuration = 0.8,
		FadeOutSeconds = 0.1,
	},

	-- =========================================================================
	-- BACKGROUND FANTASY & ANIME MUSIC (BGM)
	-- =========================================================================
	HubTheme = {
		Id = "", -- Disabled: no background music plays on game start / in the Hub
		Category = "Music",
		Volume = 0,
		Pitch = 1.0,
	},
	SanctuaryHubTheme = {
		Id = "",
		SourceFile = "bgm/upbeat_anime_theme",
		Category = "Music",
		Volume = 0.35,
		Pitch = 1.0,
	},
	DuelArenaTheme = {
		Id = "",
		SourceFile = "bgm/anime_j_rock_intro",
		Category = "Music",
		Volume = 0.48,
		Pitch = 1.0,
	},
	SummonShowcaseTheme = {
		Id = "",
		SourceFile = "bgm/anime_rock_pop_intro",
		Category = "Music",
		Volume = 0.42,
		Pitch = 1.0,
	},
	-- Biome ambient loops: 64 s seamless tracks rendered by tools/generate_biome_ambience.py.
	Biome1_Verdant = {
		Id = "rbxassetid://78274938716670",
		Category = "Music",
		Volume = 0.5,
		Pitch = 1.0,
	},
	Biome2_Fungal = {
		Id = "rbxassetid://70377304203385",
		Category = "Music",
		Volume = 0.5,
		Pitch = 1.0,
	},
	Biome3_Ashen = {
		Id = "rbxassetid://74316119352556",
		Category = "Music",
		Volume = 0.5,
		Pitch = 1.0,
	},
	Biome4_Frozen = {
		Id = "rbxassetid://84629543276557",
		Category = "Music",
		Volume = 0.5,
		Pitch = 1.0,
	},
	Biome5_Infernal = {
		Id = "rbxassetid://102444560414627",
		Category = "Music",
		Volume = 0.5,
		Pitch = 1.0,
	},
	Biome6_Thunder = {
		Id = "rbxassetid://84502529029305",
		Category = "Music",
		Volume = 0.5,
		Pitch = 1.0,
	},
	Biome7_Corrupted = {
		Id = "rbxassetid://93733643517661",
		Category = "Music",
		Volume = 0.5,
		Pitch = 1.0,
	},
	Biome8_Sunken = {
		Id = "rbxassetid://96950815191837",
		Category = "Music",
		Volume = 0.5,
		Pitch = 1.0,
	},
	Biome9_Astral = {
		Id = "rbxassetid://114468713897378",
		Category = "Music",
		Volume = 0.5,
		Pitch = 1.0,
	},
	Biome10_Abyssal = {
		Id = "rbxassetid://109197127319439",
		Category = "Music",
		Volume = 0.5,
		Pitch = 1.0,
	},
	BossBattleTheme = {
		Id = "rbxassetid://9043887091",
		SourceFile = "bgm/confrontation_bgm",
		Category = "Music",
		Volume = 0.56,
		Pitch = 1.02,
	},
	RaidBossTheme = {
		Id = "rbxassetid://9043887091",
		SourceFile = "bgm/fight_preperation_taiko_madness",
		Category = "Music",
		Volume = 0.60,
		Pitch = 1.0,
	},
	VictoryFanfare = {
		Id = "rbxassetid://4612374036",
		SourceFile = "menu_sounds/level_clear_sound",
		Category = "Music",
		Volume = 0.72,
		Pitch = 1.0,
	},
	DefeatStinger = {
		Id = "rbxassetid://139892036682632",
		SourceFile = "menu_sounds/decline_sound",
		Category = "Music",
		Volume = 0.65,
		Pitch = 0.85,
	},

	-- =========================================================================
	-- WORLD, BIOME & FACILITY AMBIENCE LOOPS
	-- =========================================================================
	FountainWater = {
		Id = "rbxassetid://9120557629",
		Category = "Ambience",
		Volume = 0.35,
		RollOffMin = 10,
		RollOffMax = 65,
	},
	FoggyWind = {
		Id = "rbxassetid://9116258071",
		Category = "Ambience",
		Volume = 0.38,
		RollOffMin = 20,
		RollOffMax = 120,
	},
	PortalVoidHum = {
		Id = "rbxassetid://9116258071",
		Category = "Ambience",
		Volume = 0.42,
		Pitch = 0.40,
		RollOffMin = 12,
		RollOffMax = 80,
	},
	ForgeHammer = {
		Id = "rbxassetid://79476956608476",
		Category = "Ambience",
		Volume = 0.45,
		Pitch = 1.40,
		RollOffMin = 10,
		RollOffMax = 70,
	},
	AmbienceVerdantForest = {
		Id = "",
		SourceFile = "animals_monsters/mixed_bird_chirping",
		Category = "Ambience",
		Volume = 0.22,
		Pitch = 1.0,
	},
	AmbienceNightCrickets = {
		Id = "",
		SourceFile = "animals_monsters/crickets",
		Category = "Ambience",
		Volume = 0.22,
		Pitch = 1.0,
	},
	AmbienceCrowOmen = {
		Id = "",
		SourceFile = "animals_monsters/crows_cawing",
		Category = "Ambience",
		Volume = 0.20,
		Pitch = 1.0,
	},
	AmbienceMechaWarfare = {
		Id = "",
		SourceFile = "ambiance/mecha_warfare",
		Category = "Ambience",
		Volume = 0.24,
		Pitch = 1.0,
	},
	AmbienceMechaWarfare2 = {
		Id = "",
		SourceFile = "ambiance/mecha_warfare_2",
		Category = "Ambience",
		Volume = 0.24,
		Pitch = 1.0,
	},
	AmbienceSciFiBattlefield = {
		Id = "",
		SourceFile = "ambiance/scifi_mecha_battlefield",
		Category = "Ambience",
		Volume = 0.24,
		Pitch = 1.0,
	},

	-- =========================================================================
	-- UI & GACHA PROGRESSION (Synced with UIAssets.luau)
	-- =========================================================================
	Click = {
		Id = "rbxassetid://139403951941162",
		SourceFile = "menu_sounds/clarification_sound",
		Category = "SFX",
		Volume = 0.56,
		Pitch = 1.05,
		PitchVariance = 0.04,
		Cooldown = 0.04,
		MaxDuration = 0.45,
		FadeOutSeconds = 0.08,
	},
	Hover = {
		Id = "rbxassetid://124419733384813",
		Category = "SFX",
		Volume = 0.25,
		Pitch = 1.0,
		PitchVariance = 0.0,
		Cooldown = 0.1,
		MaxDuration = 0.18,
		FadeOutSeconds = 0.02,
	},
	Error = {
		Id = "rbxassetid://139892036682632",
		SourceFile = "menu_sounds/decline_sound",
		Category = "SFX",
		Volume = 0.65,
		Pitch = 1.0,
		MaxDuration = 0.5,
	},
	ToastIn = {
		Id = "rbxassetid://73774648241042",
		SourceFile = "menu_sounds/clarification_sound",
		Category = "SFX",
		Volume = 0.58,
		Pitch = 1.15,
		MaxDuration = 0.6,
		FadeOutSeconds = 0.1,
	},
	WindowOpen = {
		Id = "rbxassetid://9065073444",
		SourceFile = "menu_sounds/menu_open",
		Category = "SFX",
		Volume = 0.50,
		Pitch = 1.0,
		MaxDuration = 1.0,
		FadeOutSeconds = 0.15,
	},
	TabSwitch = {
		Id = "rbxassetid://9065073444",
		SourceFile = "menu_sounds/clarification_sound",
		Category = "SFX",
		Volume = 0.35,
		Pitch = 1.2,
		MaxDuration = 0.35,
		FadeOutSeconds = 0.08,
	},
	Reward = {
		Id = "rbxassetid://4612375051",
		SourceFile = "menu_sounds/anime_points_sound",
		Category = "SFX",
		Volume = 0.68,
		Pitch = 1.08,
		MaxDuration = 0.9,
		FadeOutSeconds = 0.12,
	},
	SummonCharge = {
		Id = "rbxassetid://133193041768155",
		SourceFile = "explosions/energy_buildup_and_then_explosion",
		Category = "SFX",
		Volume = 0.72,
		Pitch = 1.0,
		TimeOffset = 0.4,
		MaxDuration = 3.2,
		FadeOutSeconds = 0.35,
	},
	SummonPulse = {
		Id = "rbxassetid://126976659766267",
		SourceFile = "explosions/emp_2",
		Category = "SFX",
		Volume = 0.68,
		Pitch = 1.12,
		MaxDuration = 1.2,
		FadeOutSeconds = 0.2,
	},
	SummonBurstCommon = {
		Id = "rbxassetid://73774648241042",
		SourceFile = "menu_sounds/prize_sound",
		Category = "SFX",
		Volume = 0.72,
		Pitch = 1.0,
		MaxDuration = 1.8,
		FadeOutSeconds = 0.25,
	},
	SummonBurstRare = {
		Id = "rbxassetid://4612374036",
		SourceFile = "abilities/reveal_magic",
		Category = "SFX",
		Volume = 0.80,
		Pitch = 1.04,
		MaxDuration = 2.4,
		FadeOutSeconds = 0.3,
	},
	SummonBurstJackpot = {
		Id = "rbxassetid://4612374036",
		SourceFile = "menu_sounds/level_clear_sound",
		Category = "SFX",
		Volume = 0.92,
		Pitch = 1.0,
		MaxDuration = 2.8,
		FadeOutSeconds = 0.35,
	},
	SummonJackpotWoah = {
		Id = "",
		SourceFile = "misc/woah",
		Category = "SFX",
		Volume = 0.55,
		Pitch = 1.0,
		MaxDuration = 1.6,
		FadeOutSeconds = 0.25,
	},
	CrowdWoahShort = {
		Id = "",
		SourceFile = "misc/woah_eng",
		Category = "SFX",
		Volume = 0.55,
		Pitch = 1.0,
		MaxDuration = 1.0,
		FadeOutSeconds = 0.15,
	},
	CardFlip = {
		Id = "rbxassetid://9065073444",
		SourceFile = "menu_sounds/menu_open",
		Category = "SFX",
		Volume = 0.55,
		Pitch = 1.25,
		MaxDuration = 0.55,
		FadeOutSeconds = 0.1,
	},
	StarTick = {
		Id = "rbxassetid://4612374036",
		SourceFile = "menu_sounds/anime_points_sound",
		Category = "SFX",
		Volume = 0.58,
		Pitch = 1.1,
		MaxDuration = 0.5,
		FadeOutSeconds = 0.08,
	},
	ResultsPop = {
		Id = "rbxassetid://9065073444",
		SourceFile = "menu_sounds/anime_points_sound",
		Category = "SFX",
		Volume = 0.52,
		Pitch = 1.18,
		MaxDuration = 0.45,
		FadeOutSeconds = 0.08,
	},
	NewBadge = {
		Id = "rbxassetid://4612374036",
		SourceFile = "menu_sounds/prize_sound",
		Category = "SFX",
		Volume = 0.65,
		Pitch = 1.15,
		MaxDuration = 1.4,
		FadeOutSeconds = 0.2,
	},
	UpgradeSuccess = {
		Id = "rbxassetid://4612374036",
		SourceFile = "menu_sounds/prize_sound",
		Category = "SFX",
		Volume = 0.85,
		Pitch = 1.05,
		MaxDuration = 2.2,
		FadeOutSeconds = 0.3,
	},
	UpgradeFailure = {
		Id = "rbxassetid://139892036682632",
		SourceFile = "menu_sounds/decline_sound",
		Category = "SFX",
		Volume = 0.70,
		Pitch = 0.92,
		MaxDuration = 0.55,
	},
})

-- Biome Index (1-10) to Music Track Key mapper
local BIOME_MUSIC_MAP: { [number]: string } = table.freeze({
	[1] = "Biome1_Verdant",
	[2] = "Biome2_Fungal",
	[3] = "Biome3_Ashen",
	[4] = "Biome4_Frozen",
	[5] = "Biome5_Infernal",
	[6] = "Biome6_Thunder",
	[7] = "Biome7_Corrupted",
	[8] = "Biome8_Sunken",
	[9] = "Biome9_Astral",
	[10] = "Biome10_Abyssal",
})

-- Biome Index (1-10) to Ambience Track Key mapper
local BIOME_AMBIENCE_MAP: { [number]: string } = table.freeze({
	[1] = "AmbienceVerdantForest",
	[2] = "AmbienceNightCrickets",
	[3] = "AmbienceCrowOmen",
	[4] = "AmbienceCrowOmen",
	[5] = "AmbienceMechaWarfare",
	[6] = "AmbienceMechaWarfare2",
	[7] = "AmbienceNightCrickets",
	[8] = "AmbienceNightCrickets",
	[9] = "AmbienceSciFiBattlefield",
	[10] = "AmbienceSciFiBattlefield",
})

function SoundCatalog.GetBiomeMusicKey(biomeIndex: number): string
	return BIOME_MUSIC_MAP[biomeIndex] or "Biome1_Verdant"
end

function SoundCatalog.GetBiomeAmbienceKey(biomeIndex: number): string?
	return BIOME_AMBIENCE_MAP[biomeIndex]
end

-- Archetype x Tier -> SoundCatalog attack cue key (Basic / Special / Skill).
SoundCatalog.ArchetypeAttackKeys = table.freeze({
	Vanguard = table.freeze({ Basic = "VanguardBasic", Special = "VanguardSpecial", Skill = "VanguardSkill" }),
	Striker = table.freeze({ Basic = "StrikerBasic", Special = "StrikerSpecial", Skill = "StrikerSkill" }),
	Marksman = table.freeze({ Basic = "MarksmanBasic", Special = "MarksmanSpecial", Skill = "MarksmanSkill" }),
	Berserker = table.freeze({ Basic = "BerserkerBasic", Special = "BerserkerSpecial", Skill = "BerserkerSkill" }),
	Healer = table.freeze({ Basic = "HealerBasic", Special = "HealerSpecial", Skill = "HealerSkill" }),
	Scholar = table.freeze({ Basic = "ScholarBasic", Special = "ScholarSpecial", Skill = "ScholarSkill" }),
})

local ARCHETYPE_TIER_ALIASES: { [string]: string } = table.freeze({
	BASIC = "Basic",
	Basic = "Basic",
	SPECIAL = "Special",
	Special = "Special",
	SKILL = "Skill",
	Skill = "Skill",
})

function SoundCatalog.GetArchetypeAttackKey(archetype: string, tier: string): string?
	local tiers = (SoundCatalog.ArchetypeAttackKeys :: any)[archetype]
	local normalizedTier = ARCHETYPE_TIER_ALIASES[tier]
	if not tiers or not normalizedTier then
		return nil
	end
	return tiers[normalizedTier]
end

function SoundCatalog.Get(name: string): SoundDefinition?
	return (SoundCatalog.Entries :: any)[name]
end

-- Picks the file to play for an entry and where to start it. Returns the content ID (nil when
-- nothing is playable) and the start time in seconds: the entry's TimeOffset when it sets one,
-- otherwise the chosen pack file's measured LeadIn, so padded silence never delays a cue.
-- Uploaded fallback IDs (`Id`) are not measured and start at TimeOffset or 0.
function SoundCatalog.Resolve(nameOrDef: string | SoundDefinition, useStudioLocal: boolean?): (string?, number)
	local def: SoundDefinition?
	if type(nameOrDef) == "string" then
		def = SoundCatalog.Get(nameOrDef)
	else
		def = nameOrDef
	end
	if not def then
		return nil, 0
	end
	local timeOffset = if type(def.TimeOffset) == "number" and def.TimeOffset > 0 then def.TimeOffset else nil

	local function fromPack(key: string): (string?, number)
		local resolved = AnimeSfxManifest.GetPlayableId(key, useStudioLocal)
		if resolved and resolved ~= "" then
			return resolved, timeOffset or AnimeSfxManifest.GetLeadIn(key)
		end
		return nil, 0
	end

	-- Prefer randomized variants if available (works both in Studio and once uploaded to AssetId).
	if def.Variants and #def.Variants > 0 then
		local count = #def.Variants
		local startIdx = math.random(1, count)
		for offset = 0, count - 1 do
			local idx = ((startIdx - 1 + offset) % count) + 1
			local resolved, startAt = fromPack(def.Variants[idx])
			if resolved then
				return resolved, startAt
			end
		end
	end

	-- Primary Anime SFX Pack file (AssetId if uploaded, else StudioId when in Studio).
	if def.SourceFile and def.SourceFile ~= "" then
		local resolved, startAt = fromPack(def.SourceFile)
		if resolved then
			return resolved, startAt
		end
	end

	if useStudioLocal and def.StudioId and def.StudioId ~= "" then
		return def.StudioId, timeOffset or 0
	end

	if def.Id ~= "" then
		return def.Id, timeOffset or 0
	end

	return nil, 0
end

function SoundCatalog.ResolveId(nameOrDef: string | SoundDefinition, useStudioLocal: boolean?): string?
	local id = SoundCatalog.Resolve(nameOrDef, useStudioLocal)
	return id
end

-- Every content ID the entries in `categories` can play (each variant and the primary file, or the
-- fallback ID), without duplicates. `firstKeys` come first so a preloader can warm them early.
function SoundCatalog.PlayableIds(
	categories: { [string]: boolean },
	useStudioLocal: boolean?,
	firstKeys: { string }?
): { string }
	local out: { string } = {}
	local seen: { [string]: boolean } = {}
	local function add(id: string?)
		if id and id ~= "" and not seen[id] then
			seen[id] = true
			table.insert(out, id)
		end
	end
	local function addEntry(def: SoundDefinition?)
		if not def or not categories[def.Category] then
			return
		end
		local packed = false
		for _, key in def.Variants or {} do
			local id = AnimeSfxManifest.GetPlayableId(key, useStudioLocal)
			packed = packed or (id ~= nil and id ~= "")
			add(id)
		end
		if def.SourceFile and def.SourceFile ~= "" then
			local id = AnimeSfxManifest.GetPlayableId(def.SourceFile, useStudioLocal)
			packed = packed or (id ~= nil and id ~= "")
			add(id)
		end
		if not packed then
			add(SoundCatalog.ResolveId(def, useStudioLocal))
		end
	end
	for _, name in firstKeys or {} do
		addEntry(SoundCatalog.Get(name))
	end
	local names: { string } = {}
	for name in SoundCatalog.Entries :: any do
		table.insert(names, name)
	end
	table.sort(names)
	for _, name in names do
		addEntry(SoundCatalog.Get(name))
	end
	return out
end

return SoundCatalog
