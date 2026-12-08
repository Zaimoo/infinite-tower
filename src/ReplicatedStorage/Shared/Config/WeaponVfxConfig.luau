--!strict
-- ReplicatedStorage/Shared/Config/WeaponVfxConfig.luau
-- Authoritative VFX band mappings, rarity palettes, element themes, and budget definitions.

export type VfxBand = number

export type ElementType = "PHYSICAL" | "WIND" | "LIGHTNING" | "CRYSTAL" | "FIRE" | "CELESTIAL" | "COSMIC" | "VOID" | "SUNLIGHT" | "ECLIPSE" | "AURORA" | "DRAGONFIRE" | "STAR_ORBIT" | "BLOOM"

export type ElementStyle = {
	PrimaryColor: Color3,
	AccentColor: Color3,
	ParticleTexture: string,
	TrailTexture: string,
	Wisps: boolean,
	Sparks: boolean,
}

-- Persistent star-promotion layers (summon-ceremony-plan PR 5): what a weapon's ★ adds on top of its rarity look.
export type StarLayer = {
	Runes: boolean, -- 2★+: engraved neon rune line along the blade/shaft
	RuneSegments: number,
	Inlay: boolean, -- 4★+: glowing edge/fuller inlay
	SecondTrail: boolean, -- 4★+: a second swing-trail layer
	Motes: boolean, -- 6★+: motes orbiting the weapon (off with Reduce Motion)
	Awakened: boolean, -- 7★: aura crown at the tip and its own hit spark
	Glow: number, -- 0..1 brightness of the star layers
}

export type ArtifactVfxProfile = {
	Band: VfxBand,
	Stars: number,
	BudgetBand: number, -- the band whose budget the rates come from: rarity band + capped star bonus
	Layers: StarLayer,
	Element: ElementType,
	Color: Color3,
	Accent: Color3,
	LightRange: number,
	LightBrightness: number,
	MoteRate: number,
	AuraRate: number,
}

local WeaponVfxConfig = {}

-- 16 Rarity Tiers mapped to Bands (0-5)
-- Every launch tier (1-7) progresses smoothly from clean physical to pinnacle cosmic radiance.
WeaponVfxConfig.RarityBands = table.freeze({
	[1]  = 0, -- Common (Clean materials, silver attack trail)
	[2]  = 1, -- Uncommon (Tip glint sparkles, elemental swing trail)
	[3]  = 2, -- Rare (PointLight, spark motes, swing trail)
	[4]  = 3, -- Superior (PointLight, drifting motes, soft aura wisps, trail)
	[5]  = 4, -- Exalted (Radiant PointLight, energetic motes, flame/solar aura, 2-layer trail)
	[6]  = 5, -- Legendary (Brilliant PointLight, dense motes, celestial aura, wide trail)
	[7]  = 5, -- Mythical / Launch Origin (Cosmic aura, starburst motes, pinnacle radiance)
	[8]  = 5, -- Transcendent
	[9]  = 5, -- Ascendant
	[10] = 5, -- Ethereal
	[11] = 5, -- Immortal
	[12] = 5, -- Divine
	[13] = 5, -- Celestial
	[14] = 5, -- Primordial
	[15] = 5, -- Supreme
	[16] = 5, -- Origin
} :: { [number]: VfxBand })

-- Standard Rarity Hex / Color palette
WeaponVfxConfig.RarityColors = table.freeze({
	[1]  = Color3.fromHex("#B0B0B0"), -- Common
	[2]  = Color3.fromHex("#4BB543"), -- Uncommon
	[3]  = Color3.fromHex("#2980B9"), -- Rare
	[4]  = Color3.fromHex("#8E44AD"), -- Superior
	[5]  = Color3.fromHex("#D35400"), -- Exalted
	[6]  = Color3.fromHex("#F1C40F"), -- Legendary
	[7]  = Color3.fromHex("#E74C3C"), -- Mythical
	[8]  = Color3.fromHex("#1ABC9C"), -- Transcendent
	[9]  = Color3.fromHex("#E056FD"), -- Ascendant
	[10] = Color3.fromHex("#686DE0"), -- Ethereal
	[11] = Color3.fromHex("#FF7979"), -- Immortal
	[12] = Color3.fromHex("#F9CA24"), -- Divine
	[13] = Color3.fromHex("#00D2D3"), -- Celestial
	[14] = Color3.fromHex("#FF3838"), -- Primordial
	[15] = Color3.fromHex("#BADC58"), -- Supreme
	[16] = Color3.fromHex("#FF9FF3"), -- Origin
} :: { [number]: Color3 })

-- Elemental visual profiles
WeaponVfxConfig.Elements = table.freeze({
	PHYSICAL = table.freeze({
		PrimaryColor = Color3.fromRGB(220, 220, 230),
		AccentColor = Color3.fromRGB(180, 180, 190),
		ParticleTexture = "", -- Soft circle
		TrailTexture = "",
		Wisps = false,
		Sparks = false,
	}),
	WIND = table.freeze({
		PrimaryColor = Color3.fromRGB(110, 235, 160),
		AccentColor = Color3.fromRGB(180, 255, 215),
		ParticleTexture = "",
		TrailTexture = "",
		Wisps = true,
		Sparks = false,
	}),
	LIGHTNING = table.freeze({
		PrimaryColor = Color3.fromRGB(80, 205, 255),
		AccentColor = Color3.fromRGB(240, 250, 140),
		ParticleTexture = "", -- Star sparkle
		TrailTexture = "",
		Wisps = false,
		Sparks = true,
	}),
	CRYSTAL = table.freeze({
		PrimaryColor = Color3.fromRGB(185, 115, 255),
		AccentColor = Color3.fromRGB(80, 230, 255),
		ParticleTexture = "",
		TrailTexture = "",
		Wisps = false,
		Sparks = true,
	}),
	FIRE = table.freeze({
		PrimaryColor = Color3.fromRGB(255, 95, 30),
		AccentColor = Color3.fromRGB(255, 215, 60),
		ParticleTexture = "",
		TrailTexture = "",
		Wisps = true,
		Sparks = true,
	}),
	CELESTIAL = table.freeze({
		PrimaryColor = Color3.fromRGB(255, 230, 130),
		AccentColor = Color3.fromRGB(255, 255, 255),
		ParticleTexture = "",
		TrailTexture = "",
		Wisps = true,
		Sparks = true,
	}),
	COSMIC = table.freeze({
		PrimaryColor = Color3.fromRGB(240, 75, 110),
		AccentColor = Color3.fromRGB(140, 85, 255),
		ParticleTexture = "",
		TrailTexture = "",
		Wisps = true,
		Sparks = true,
	}),
	VOID = table.freeze({
		PrimaryColor = Color3.fromRGB(255, 135, 240),
		AccentColor = Color3.fromRGB(90, 230, 255),
		ParticleTexture = "",
		TrailTexture = "",
		Wisps = true,
		Sparks = false,
	}),
	SUNLIGHT = table.freeze({
		PrimaryColor = Color3.fromRGB(255, 215, 95),
		AccentColor = Color3.fromRGB(255, 252, 232),
		ParticleTexture = "",
		TrailTexture = "",
		Wisps = true,
		Sparks = true,
	}),
	ECLIPSE = table.freeze({
		PrimaryColor = Color3.fromRGB(35, 28, 46),
		AccentColor = Color3.fromRGB(255, 208, 90),
		ParticleTexture = "",
		TrailTexture = "",
		Wisps = true,
		Sparks = true,
	}),
	AURORA = table.freeze({
		PrimaryColor = Color3.fromRGB(68, 235, 212),
		AccentColor = Color3.fromRGB(228, 120, 235),
		ParticleTexture = "",
		TrailTexture = "",
		Wisps = true,
		Sparks = true,
	}),
	DRAGONFIRE = table.freeze({
		PrimaryColor = Color3.fromRGB(245, 175, 42),
		AccentColor = Color3.fromRGB(220, 42, 42),
		ParticleTexture = "",
		TrailTexture = "",
		Wisps = true,
		Sparks = true,
	}),
	STAR_ORBIT = table.freeze({
		PrimaryColor = Color3.fromRGB(255, 212, 95),
		AccentColor = Color3.fromRGB(62, 118, 230),
		ParticleTexture = "",
		TrailTexture = "",
		Wisps = true,
		Sparks = true,
	}),
	BLOOM = table.freeze({
		PrimaryColor = Color3.fromRGB(110, 224, 152),
		AccentColor = Color3.fromRGB(255, 218, 118),
		ParticleTexture = "",
		TrailTexture = "",
		Wisps = true,
		Sparks = true,
	}),
} :: { [ElementType]: ElementStyle })

-- Specific mapping for Bows and future weapon types
WeaponVfxConfig.ArtifactElements = table.freeze({
	-- Bows
	art_hunters_shortbow = "PHYSICAL",
	art_reinforced_longbow = "PHYSICAL",
	art_recurve_composite = "WIND",
	art_gale_force_composite = "WIND",
	art_stormstrider_longbow = "LIGHTNING",
	art_thunderhead_recurve = "LIGHTNING",
	art_crystal_greatbow = "CRYSTAL",
	art_prismatic_arbalest = "CRYSTAL",
	art_phoenix_flatbow = "FIRE",
	art_solar_flare_recurve = "FIRE",
	art_celestial_zenith = "CELESTIAL",
	art_supernova_greatbow = "COSMIC",
	art_astrea_cosmic_bow = "COSMIC",
	art_infinity_genesis_bow = "VOID",

	-- Swords & Shields (Vanguard)
	art_iron_broadsword = "PHYSICAL",
	art_tempered_bastard_sword = "PHYSICAL",
	art_runic_longsword = "WIND",
	art_knightly_estoc = "PHYSICAL",
	art_paladin_spatha = "CELESTIAL",
	art_vanguard_warden_bastion = "LIGHTNING",
	art_crystal_claymore = "CRYSTAL",
	art_resonant_bulwark = "CRYSTAL",
	art_paladin_claymore = "CELESTIAL",
	art_aegis_of_valor = "CELESTIAL",
	art_blade_of_the_rift = "COSMIC",
	art_aegis_core = "COSMIC",
	art_astral_executioner = "COSMIC",
	art_genesis_worldbreaker = "VOID",

	-- Striker Dual Daggers (Batch 3)
	art_rusty_daggers = "PHYSICAL",
	art_serrated_skewers = "PHYSICAL",
	art_viper_kris = "WIND",
	art_silent_dirks = "PHYSICAL",
	art_shadow_fangs = "VOID",
	art_phantom_stiletto = "CRYSTAL",
	art_phantom_edge = "CRYSTAL",
	art_nightstalker_katar = "LIGHTNING",
	art_bloodthirst_twinblades = "FIRE",
	art_crimson_carnage = "FIRE",
	art_eclipse_daggers = "CELESTIAL",
	art_abyssal_razor = "VOID",
	art_abyssal_ravagers = "COSMIC",
	art_void_reapers = "VOID",

	-- Berserker Axes (Batch 4)
	art_miner_pickaxe = "PHYSICAL",
	art_heavy_hewing_axe = "PHYSICAL",
	art_canyon_splitter = "CRYSTAL",
	art_quakestone_greataxe = "PHYSICAL",
	art_battleaxe_cleaver = "LIGHTNING",
	art_iron_juggernaut_cleaver = "FIRE",
	art_magma_behemoth = "FIRE",
	art_obsidian_hell_splitter = "FIRE",
	art_titan_earthshaker = "CELESTIAL",
	art_mountain_breaker = "PHYSICAL",
	art_valkyrie_waraxe = "CELESTIAL",
	art_world_shaper = "CELESTIAL",
	art_world_carver = "VOID",
	art_genesis_sunderer = "COSMIC",

	-- Scholar Staves (Batch 5)
	art_apprentice_cane = "PHYSICAL",
	art_scholars_spire = "PHYSICAL",
	art_ruby_staff = "FIRE",
	art_pyromancers_torch_rod = "FIRE",
	art_frostweaver_scepter = "CRYSTAL",
	art_glacial_monolith = "CRYSTAL",
	art_archmage_rod = "LIGHTNING",
	art_chronomancers_spindle = "LIGHTNING",
	art_infernal_pillar = "FIRE",
	art_void_channeler = "VOID",
	art_solaris_sunburst = "CELESTIAL",
	art_chronos_stave = "CELESTIAL",
	art_eye_of_singularity = "VOID",
	art_omega_archon_caduceus = "COSMIC",

	-- Healer Tomes (Batch 6)
	art_novice_tome = "PHYSICAL",
	art_acolytes_litany = "PHYSICAL",
	art_cleric_scripture = "CELESTIAL",
	art_mendicants_psalter = "CELESTIAL",
	art_hermetic_grimoire = "WIND",
	art_restorative_codex = "CRYSTAL",
	art_valeria_sanctuary = "CELESTIAL",
	art_seraphs_testament = "CELESTIAL",
	art_necronomicon_pages = "VOID",
	art_lifebinders_chronicle = "WIND",
	art_seraphic_psalms = "CELESTIAL",
	art_divine_providence = "CELESTIAL",
	art_akashic_records = "COSMIC",
	art_book_of_primordial_genesis = "VOID",

	-- The Gilded Anvil (Band 6 Gildforged)
	art_gild_dawnwarden_oath = "SUNLIGHT",
	art_gild_eclipse_sisters = "ECLIPSE",
	art_gild_aurora_skyhook = "AURORA",
	art_gild_wyrmheart_cleaver = "DRAGONFIRE",
	art_gild_ninth_sky_orrery = "STAR_ORBIT",
	art_gild_evergarden_codex = "BLOOM",
} :: { [string]: ElementType })

local GILDED_ARTIFACTS: { [string]: boolean } = table.freeze({
	art_gild_dawnwarden_oath = true,
	art_gild_eclipse_sisters = true,
	art_gild_aurora_skyhook = true,
	art_gild_wyrmheart_cleaver = true,
	art_gild_ninth_sky_orrery = true,
	art_gild_evergarden_codex = true,
})

-- Balanced particle & lighting rates: punchy, radiant anime VFX accents with clear gameplay presence
WeaponVfxConfig.Budget = table.freeze({
	Band1 = table.freeze({ MoteRate = 2,  AuraRate = 0,  LightRange = 3.2,  LightBrightness = 0.22 }),
	Band2 = table.freeze({ MoteRate = 4,  AuraRate = 0,  LightRange = 4.2,  LightBrightness = 0.35 }),
	Band3 = table.freeze({ MoteRate = 6,  AuraRate = 6,  LightRange = 5.2,  LightBrightness = 0.48 }),
	Band4 = table.freeze({ MoteRate = 10, AuraRate = 10, LightRange = 6.2,  LightBrightness = 0.60 }),
	Band5 = table.freeze({ MoteRate = 14, AuraRate = 14, LightRange = 7.2,  LightBrightness = 0.75 }),
	Band6 = table.freeze({ MoteRate = 18, AuraRate = 18, LightRange = 8.5,  LightBrightness = 0.90 }),
})

WeaponVfxConfig.StarLayers = table.freeze({
	[1] = table.freeze({ Runes = false, RuneSegments = 0, Inlay = false, SecondTrail = false, Motes = false, Awakened = false, Glow = 0 }),
	[2] = table.freeze({ Runes = true, RuneSegments = 4, Inlay = false, SecondTrail = false, Motes = false, Awakened = false, Glow = 0.35 }),
	[3] = table.freeze({ Runes = true, RuneSegments = 6, Inlay = false, SecondTrail = false, Motes = false, Awakened = false, Glow = 0.5 }),
	[4] = table.freeze({ Runes = true, RuneSegments = 6, Inlay = true, SecondTrail = true, Motes = false, Awakened = false, Glow = 0.6 }),
	[5] = table.freeze({ Runes = true, RuneSegments = 8, Inlay = true, SecondTrail = true, Motes = false, Awakened = false, Glow = 0.75 }),
	[6] = table.freeze({ Runes = true, RuneSegments = 8, Inlay = true, SecondTrail = true, Motes = true, Awakened = false, Glow = 0.85 }),
	[7] = table.freeze({ Runes = true, RuneSegments = 10, Inlay = true, SecondTrail = true, Motes = true, Awakened = true, Glow = 1 }),
} :: { [number]: StarLayer })

-- Stars at which the effect budget steps up one band (capped at +1, never past Band 5).
WeaponVfxConfig.STAR_BUDGET_BONUS_AT = 4

function WeaponVfxConfig.GetStarLayer(stars: number?, isGildforged: boolean?): StarLayer
	local n = tonumber(stars) or 1
	if n ~= n then
		n = 1
	end
	local layer = WeaponVfxConfig.StarLayers[math.clamp(math.floor(n), 1, 7)]
	if isGildforged then
		-- Gildforged weapons keep their bespoke look: only the rune and inlay layers are added.
		return {
			Runes = layer.Runes,
			RuneSegments = layer.RuneSegments,
			Inlay = layer.Inlay,
			SecondTrail = false,
			Motes = false,
			Awakened = false,
			Glow = layer.Glow,
		}
	end
	return layer
end

-- Tier signatures: one idle effect per launch tier that gives each rarity its own character on the weapon itself
-- (pedestal, equipped heroes, workers), on top of the band glints/lights/auras above. Enhanced (high-stat)
-- weapons add the EnhancedSignature layer. Gildforged weapons keep their bespoke Band 6 look and get neither.
-- Anchor: "Tip" | "Core" | "Base" | "Span" (Span = base, core and tip, rate split three ways).
-- Color: "Tier" (rarity colour), "Accent" (element accent), "White", or a Color3.
export type EmitterSpec = {
	Name: string,
	Anchor: string,
	Texture: string,
	Rate: number,
	Lifetime: { number },
	Speed: { number },
	Spread: number,
	Size: { number }, -- start, peak, end
	Transparency: { number }, -- start, mid, end
	Color: any,
	Color2: any?,
	LightEmission: number,
	Acceleration: Vector3?,
	RotSpeed: number?,
	Drag: number?,
	Up: boolean?, -- emit upward (EmissionDirection Top) instead of all around
	Locked: boolean?, -- LockedToPart
}

local SPARKLE = "rbxasset://textures/particles/sparkles_main.dds"
local FIRE = "rbxasset://textures/particles/fire_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local SPARK = "rbxassetid://243660364"
WeaponVfxConfig.Textures = table.freeze({ Sparkle = SPARKLE, Fire = FIRE, Smoke = SMOKE, Spark = SPARK })

WeaponVfxConfig.TierSignatures = table.freeze({
	-- Common: a whetstone glint flashes along the edge now and then.
	[1] = { Label = "Whetstone glint", Emitters = {
		{ Name = "Vfx_SigGlint", Anchor = "Span", Texture = SPARKLE, Rate = 0.9, Lifetime = { 0.18, 0.3 }, Speed = { 0, 0 }, Spread = 0,
			Size = { 0, 0.45, 0 }, Transparency = { 0, 0, 1 }, Color = "White", LightEmission = 1, RotSpeed = 180 },
	} },
	-- Uncommon: verdant wisps drift off the blade like leaves on a breeze.
	[2] = { Label = "Verdant wisps", Emitters = {
		{ Name = "Vfx_SigWisps", Anchor = "Span", Texture = SPARKLE, Rate = 3, Lifetime = { 1.2, 1.8 }, Speed = { 0.2, 0.5 }, Spread = 180,
			Size = { 0.06, 0.16, 0 }, Transparency = { 1, 0.2, 1 }, Color = "Tier", Color2 = Color3.fromRGB(210, 255, 190), LightEmission = 0.8,
			Acceleration = Vector3.new(0.4, -0.25, 0), RotSpeed = 90, Drag = 0.8 },
	} },
	-- Rare: static sparks crackle off the edge.
	[3] = { Label = "Static sparks", Emitters = {
		{ Name = "Vfx_SigSparks", Anchor = "Span", Texture = SPARK, Rate = 6, Lifetime = { 0.08, 0.16 }, Speed = { 3, 6 }, Spread = 180,
			Size = { 0.12, 0.08, 0 }, Transparency = { 0, 0.1, 1 }, Color = "White", Color2 = "Tier", LightEmission = 1, Drag = 4 },
	} },
	-- Superior: arcane glyphs orbit the weapon in a slow halo.
	[4] = { Label = "Arcane glyphs", Emitters = {
		{ Name = "Vfx_SigGlyphs", Anchor = "Core", Texture = SPARKLE, Rate = 4, Lifetime = { 1.4, 2.0 }, Speed = { 0.4, 0.7 }, Spread = 180,
			Size = { 0, 0.3, 0 }, Transparency = { 1, 0, 1 }, Color = "Tier", Color2 = "White", LightEmission = 1, RotSpeed = 120, Drag = 1.5, Locked = true },
		{ Name = "Vfx_SigGlyphTip", Anchor = "Tip", Texture = SPARKLE, Rate = 1.5, Lifetime = { 0.6, 0.9 }, Speed = { 0, 0.2 }, Spread = 180,
			Size = { 0, 0.5, 0 }, Transparency = { 1, 0, 1 }, Color = "White", Color2 = "Tier", LightEmission = 1, RotSpeed = 60 },
	} },
	-- Exalted: the blade burns, flames licking upward with embers.
	[5] = { Label = "Living flame", Emitters = {
		{ Name = "Vfx_SigFlame", Anchor = "Span", Texture = FIRE, Rate = 9, Lifetime = { 0.35, 0.6 }, Speed = { 0.6, 1.2 }, Spread = 12,
			Size = { 0.35, 0.28, 0 }, Transparency = { 0.4, 0.55, 1 }, Color = Color3.fromRGB(255, 200, 90), Color2 = "Tier", LightEmission = 1, Up = true, RotSpeed = 40 },
		{ Name = "Vfx_SigEmbers", Anchor = "Span", Texture = SPARK, Rate = 4, Lifetime = { 0.8, 1.3 }, Speed = { 1, 2 }, Spread = 25,
			Size = { 0.1, 0.07, 0 }, Transparency = { 0, 0.2, 1 }, Color = Color3.fromRGB(255, 220, 140), Color2 = "Tier", LightEmission = 1, Up = true,
			Acceleration = Vector3.new(0, 1.2, 0) },
	} },
	-- Legendary: a radiant halo, golden light motes rising and a slow pulse of glory.
	[6] = { Label = "Radiant halo", Emitters = {
		{ Name = "Vfx_SigHalo", Anchor = "Core", Texture = SPARKLE, Rate = 2, Lifetime = { 1.0, 1.4 }, Speed = { 0, 0 }, Spread = 0,
			Size = { 1.2, 2.0, 1.6 }, Transparency = { 1, 0.78, 1 }, Color = "Tier", Color2 = "White", LightEmission = 1, Locked = true, RotSpeed = 20 },
		{ Name = "Vfx_SigRadiance", Anchor = "Span", Texture = SPARKLE, Rate = 6, Lifetime = { 0.9, 1.4 }, Speed = { 0.8, 1.5 }, Spread = 30,
			Size = { 0, 0.32, 0 }, Transparency = { 1, 0, 1 }, Color = Color3.fromRGB(255, 244, 200), Color2 = "Tier", LightEmission = 1, Up = true, RotSpeed = 90 },
	} },
	-- Mythical: a cosmic rift, dark smoke coiling around crimson lightning and star motes.
	[7] = { Label = "Cosmic rift", Emitters = {
		{ Name = "Vfx_SigVoid", Anchor = "Span", Texture = SMOKE, Rate = 5, Lifetime = { 0.9, 1.4 }, Speed = { 0.2, 0.5 }, Spread = 180,
			Size = { 0.25, 0.6, 0.8 }, Transparency = { 1, 0.55, 1 }, Color = Color3.fromRGB(40, 10, 40), Color2 = Color3.fromRGB(90, 20, 60), LightEmission = 0,
			RotSpeed = 45, Drag = 1 },
		{ Name = "Vfx_SigLightning", Anchor = "Span", Texture = SPARK, Rate = 10, Lifetime = { 0.05, 0.1 }, Speed = { 5, 9 }, Spread = 180,
			Size = { 0.16, 0.1, 0 }, Transparency = { 0, 0, 1 }, Color = "White", Color2 = "Tier", LightEmission = 1 },
		{ Name = "Vfx_SigStars", Anchor = "Core", Texture = SPARKLE, Rate = 3, Lifetime = { 1.2, 1.8 }, Speed = { 0.3, 0.6 }, Spread = 180,
			Size = { 0, 0.35, 0 }, Transparency = { 1, 0, 1 }, Color = Color3.fromRGB(255, 210, 240), Color2 = "Tier", LightEmission = 1, RotSpeed = 140, Locked = true },
	} },
} :: { [number]: { Label: string, Emitters: { EmitterSpec } } })

-- Enhanced (high-stat) weapons: a cyan runic enchantment spiralling along the weapon, whatever the tier.
WeaponVfxConfig.EnhancedColor = Color3.fromRGB(140, 220, 255)
WeaponVfxConfig.EnhancedSignature = table.freeze({ Label = "Runic enchantment", Emitters = {
	{ Name = "Vfx_EnchRunes", Anchor = "Span", Texture = SPARKLE, Rate = 4, Lifetime = { 0.7, 1.1 }, Speed = { 0.3, 0.6 }, Spread = 180,
		Size = { 0, 0.26, 0 }, Transparency = { 1, 0, 1 }, Color = Color3.fromRGB(140, 220, 255), Color2 = "White", LightEmission = 1, RotSpeed = 200,
		Drag = 2, Locked = true },
	{ Name = "Vfx_EnchSheen", Anchor = "Core", Texture = SPARKLE, Rate = 0.8, Lifetime = { 0.8, 1.0 }, Speed = { 0, 0 }, Spread = 0,
		Size = { 0.6, 1.3, 0.9 }, Transparency = { 1, 0.7, 1 }, Color = Color3.fromRGB(140, 220, 255), LightEmission = 1, Locked = true },
} } :: { Label: string, Emitters: { EmitterSpec } })

-- The signature layers for a weapon: its tier (Mythical and above share Mythical's) and, when Enhanced, the enchantment.
function WeaponVfxConfig.GetSignatures(rarityTier: number?, isEnhanced: boolean?, isGildforged: boolean?): { { Label: string, Emitters: { EmitterSpec } } }
	if isGildforged then
		return {}
	end
	local n = tonumber(rarityTier) or 1
	if n ~= n then
		n = 1
	end
	local out = { WeaponVfxConfig.TierSignatures[math.clamp(math.floor(n), 1, 7)] }
	if isEnhanced then
		table.insert(out, WeaponVfxConfig.EnhancedSignature)
	end
	return out
end

function WeaponVfxConfig.IsGildforgedId(artifactId: string?): boolean
	return artifactId ~= nil and GILDED_ARTIFACTS[artifactId] == true
end

function WeaponVfxConfig.GetProfile(artifactId: string?, rarityTier: number?, stars: number?): ArtifactVfxProfile
	local tier = math.clamp(rarityTier or 1, 1, 16)
	local isGilded = WeaponVfxConfig.IsGildforgedId(artifactId)
	local band = if isGilded then 6 else (WeaponVfxConfig.RarityBands[tier] or 0)
	local starCount = math.clamp(math.floor(tonumber(stars) or 1), 1, 7)
	local starBonus = if not isGilded and starCount >= WeaponVfxConfig.STAR_BUDGET_BONUS_AT then 1 else 0
	local budgetBand = if isGilded then 6 else math.min(band + starBonus, 5)
	local rarityColor = WeaponVfxConfig.RarityColors[tier] or Color3.fromRGB(180, 180, 180)
	local elemKey = (artifactId and WeaponVfxConfig.ArtifactElements[artifactId]) or "PHYSICAL"
	local elemStyle = WeaponVfxConfig.Elements[elemKey] or WeaponVfxConfig.Elements.PHYSICAL

	local bConfig = if budgetBand == 1 then WeaponVfxConfig.Budget.Band1
		elseif budgetBand == 2 then WeaponVfxConfig.Budget.Band2
		elseif budgetBand == 3 then WeaponVfxConfig.Budget.Band3
		elseif budgetBand == 4 then WeaponVfxConfig.Budget.Band4
		elseif budgetBand == 5 then WeaponVfxConfig.Budget.Band5
		elseif budgetBand == 6 then WeaponVfxConfig.Budget.Band6
		else nil

	return {
		Band = band,
		Stars = starCount,
		BudgetBand = budgetBand,
		Layers = WeaponVfxConfig.GetStarLayer(starCount, isGilded),
		Element = elemKey,
		Color = if isGilded then elemStyle.PrimaryColor else rarityColor,
		Accent = elemStyle.AccentColor,
		LightRange = bConfig and bConfig.LightRange or 0,
		LightBrightness = bConfig and bConfig.LightBrightness or 0,
		MoteRate = bConfig and bConfig.MoteRate or 0,
		AuraRate = bConfig and bConfig.AuraRate or 0,
	}
end

return table.freeze(WeaponVfxConfig)
