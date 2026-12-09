--!strict
-- Pure, DataModel-free rules deciding when 3D portal walk-outs trigger, how pack climaxes are
-- selected, and which palette/set-piece theme applies to normal banners and Robux Premium Packs.

local SummonCutsceneRules = {}

SummonCutsceneRules.EXALTED_MIN_RARITY = 6
SummonCutsceneRules.MIRROR_ASCENDANT_MIN_RARITY = 9
SummonCutsceneRules.BREACH_DURATION = 0.65
SummonCutsceneRules.WALK_DURATION = 1.60
SummonCutsceneRules.WALK_DISTANCE = 5.8
SummonCutsceneRules.POSE_DURATION = 2.30
SummonCutsceneRules.SUPERIOR_MIN_RARITY = 4
-- Legendary and higher heroes always come out of the portal and pose, new or repeat (GDD §4.1.1).
SummonCutsceneRules.LEGENDARY_MIN_RARITY = 5

-- Arrival timings (docs/summon-ceremony-plan.md §3, PR 4). GLIMPSE (Superior/Legendary first discovery) is a breach and
-- the pose, no walk. POSE (a Legendary+ repeat) is the same at a quicker clip. FULL is the long first-discovery shot
-- list: a longer rim-lit breach, the walk, the pose with an epithet, then the contract beat.
SummonCutsceneRules.ARRIVAL_TIMINGS = table.freeze({
	FULL = table.freeze({ Breach = 1.40, Walk = 2.10, Pose = 2.30, Pledge = 1.50 }),
	GLIMPSE = table.freeze({ Breach = 0.55, Walk = 0, Pose = 1.90, Pledge = 0 }),
	POSE = table.freeze({ Breach = 0.40, Walk = 0, Pose = 2.00, Pledge = 0 }),
})

export type Arrival = "FULL" | "GLIMPSE" | "POSE" | "CARD"

export type ArchetypePresentation = {
	Archetype: string,
	WeaponType: string,
	SplashSubtitle: string,
	VfxStyle: "BASTION" | "TWIN_SLASH" | "STAR_ARROW" | "EARTH_SLAM" | "ARCANE_ORBIT" | "SANCTUARY_HALO",
	CameraOffset: { number },
	LookOffset: { number },
}

export type WalkoutContext = {
	PackKind: string?,
	BannerId: string?,
	BatchCount: number?,
	Index: number?,
	BestIndex: number?,
	BestRarity: number?,
	IsNew: boolean?,
	IsNewMap: { [string]: boolean }?,
}

export type CutsceneTheme = {
	Mode: "LEGENDARY" | "MYTHICAL" | "STAR_PACK" | "GILDED_MIRROR" | "GILDED_ANVIL" | "TREASURY",
	Primary: Color3,
	Secondary: Color3,
	Rim: Color3,
	PortalCore: Color3,
	LightningColor: Color3,
	Eyebrow: string,
	TierLabel: string,
	WalkDuration: number,
	WalkDistance: number,
	PoseDuration: number,
	IsPremium: boolean,
}

-- Arrival labels are the real rarity names (HeroCatalog.RarityNames), upper-cased. Never a star word.
local RARITY_NAMES = { "Common", "Uncommon", "Rare", "Superior", "Legendary", "Exalted", "Mythical", "Transcendent",
	"Ascendant", "Ethereal", "Immortal" }

function SummonCutsceneRules.RarityLabel(rarity: number?): string
	local r = math.clamp(math.floor(if type(rarity) == "number" then rarity else 1), 1, #RARITY_NAMES)
	return string.upper(RARITY_NAMES[r])
end

local function itemRarity(item: any): number
	if type(item) ~= "table" then
		return 1
	end
	local r = item.Rarity or item.Tier
	if type(r) == "number" then
		return r
	end
	return 1
end

local function itemPower(item: any): number
	if type(item) ~= "table" then
		return 0
	end
	if type(item.Power) == "number" then
		return item.Power
	end
	return 0
end

local function itemIsNew(item: any, isNewMap: { [string]: boolean }?): boolean
	if type(item) ~= "table" then
		return false
	end
	if item.IsNew == true then
		return true
	end
	if isNewMap and type(item.UUID) == "string" then
		return isNewMap[item.UUID] == true
	end
	return false
end

local function normalizeKind(bannerOrPackKind: string?): string
	if type(bannerOrPackKind) ~= "string" then
		return "NORMAL"
	end
	return string.upper(bannerOrPackKind)
end

-- Finds the climax hero in a summon batch (highest rarity, then highest power, then earliest slot).
function SummonCutsceneRules.FindBestHeroIndex(heroes: { any }): (number, number)
	local bestIdx = 1
	local bestRarity = -1
	local bestPower = -1
	for i, hero in ipairs(heroes) do
		local r = itemRarity(hero)
		local p = itemPower(hero)
		if r > bestRarity or (r == bestRarity and p > bestPower) then
			bestIdx = i
			bestRarity = r
			bestPower = p
		end
	end
	if #heroes == 0 then
		return 0, 0
	end
	return bestIdx, math.max(bestRarity, 1)
end

-- Decides whether a single pull gets a full 3D portal walk-out + SummonPose cutscene.
function SummonCutsceneRules.ShouldPlayHeroWalkout(hero: any, context: WalkoutContext?): boolean
	local ctx = context or {}
	local kind = normalizeKind(ctx.PackKind or ctx.BannerId)
	local rarity = itemRarity(hero)
	local isNew = if ctx.IsNew ~= nil then ctx.IsNew == true else itemIsNew(hero, ctx.IsNewMap)

	if kind == "MIRROR_SPARK" then
		return true
	elseif kind == "GILDED_MIRROR" then
		local batchCount = ctx.BatchCount or 1
		if batchCount <= 1 then
			return true
		end
		if isNew or rarity >= SummonCutsceneRules.MIRROR_ASCENDANT_MIN_RARITY then
			return true
		end
		if ctx.BestIndex ~= nil and ctx.Index ~= nil and ctx.Index == ctx.BestIndex then
			return true
		end
		return false
	elseif kind == "STAR_PACK" then
		if rarity >= SummonCutsceneRules.EXALTED_MIN_RARITY then
			return true
		end
		-- Guarantee every Star's Arrival Pack buyer sees at least one Celestial Starfall walk-out.
		if ctx.BestRarity ~= nil and ctx.BestRarity < SummonCutsceneRules.EXALTED_MIN_RARITY then
			return ctx.Index ~= nil and ctx.BestIndex ~= nil and ctx.Index == ctx.BestIndex
		end
		return false
	end

	-- Standard Gem/Gold hero banners (CALL_OF_THE_RIFT, A_STARS_ARRIVAL, etc.):
	return rarity >= SummonCutsceneRules.EXALTED_MIN_RARITY
end

-- The arrival matrix (plan §3) before the Ceremony level: what a pull earns on its own.
--   Common-Rare                       CARD
--   Superior               new: GLIMPSE  repeat: CARD (shiny)
--   Legendary              new: GLIMPSE  repeat: POSE
--   Exalted / Mythical     new: FULL     repeat: POSE
-- Robux packs keep their own walk-out rules: a pack walk-out is FULL when new, POSE when a repeat.
function SummonCutsceneRules.ResolveArrival(hero: any, context: WalkoutContext?): Arrival
	local ctx = context or {}
	local kind = normalizeKind(ctx.PackKind or ctx.BannerId)
	local rarity = itemRarity(hero)
	local isNew = if ctx.IsNew ~= nil then ctx.IsNew == true else itemIsNew(hero, ctx.IsNewMap)
	if kind == "MIRROR_SPARK" or kind == "GILDED_MIRROR" or kind == "STAR_PACK" then
		if not SummonCutsceneRules.ShouldPlayHeroWalkout(hero, ctx) then
			return "CARD"
		end
		return if isNew then "FULL" else "POSE"
	end
	if rarity >= SummonCutsceneRules.EXALTED_MIN_RARITY then
		return if isNew then "FULL" else "POSE"
	elseif rarity >= SummonCutsceneRules.LEGENDARY_MIN_RARITY then
		return if isNew then "GLIMPSE" else "POSE"
	elseif rarity >= SummonCutsceneRules.SUPERIOR_MIN_RARITY then
		return if isNew then "GLIMPSE" else "CARD"
	end
	return "CARD"
end

-- The arrival for every hero in a batch (Index / BestIndex filled in for the pack rules).
function SummonCutsceneRules.ComputeArrivalPlan(heroes: { any }, context: WalkoutContext?): { Arrival }
	local ctx = context or {}
	local count = #heroes
	local bestIdx, bestRarity = SummonCutsceneRules.FindBestHeroIndex(heroes)
	local plan: { Arrival } = table.create(count, "CARD" :: Arrival)
	for i, hero in ipairs(heroes) do
		plan[i] = SummonCutsceneRules.ResolveArrival(hero, {
			PackKind = ctx.PackKind,
			BannerId = ctx.BannerId,
			BatchCount = count,
			Index = i,
			BestIndex = bestIdx,
			BestRarity = bestRarity,
			IsNew = itemIsNew(hero, ctx.IsNewMap),
			IsNewMap = ctx.IsNewMap,
		})
	end
	return plan
end

-- Computes walk-out eligibility flags for every hero in a batch.
function SummonCutsceneRules.ComputeHeroWalkoutPlan(heroes: { any }, context: WalkoutContext?): { boolean }
	local ctx = context or {}
	local count = #heroes
	local bestIdx, bestRarity = SummonCutsceneRules.FindBestHeroIndex(heroes)
	local plan = table.create(count, false)
	for i, hero in ipairs(heroes) do
		plan[i] = SummonCutsceneRules.ShouldPlayHeroWalkout(hero, {
			PackKind = ctx.PackKind,
			BannerId = ctx.BannerId,
			BatchCount = count,
			Index = i,
			BestIndex = bestIdx,
			BestRarity = bestRarity,
			IsNew = itemIsNew(hero, ctx.IsNewMap),
			IsNewMap = ctx.IsNewMap,
		})
	end
	return plan
end

-- Resolves the visual set-piece, lighting palette, and text banner for a walk-out or pack cutscene. `isNew = false`
-- marks a repeat, so a Superior/Legendary arrival does not claim a first discovery.
function SummonCutsceneRules.ResolveCutsceneTheme(rarity: number?, bannerOrPackKind: string?, isNew: boolean?): CutsceneTheme
	local r = if type(rarity) == "number" then math.floor(rarity) else 6
	local kind = normalizeKind(bannerOrPackKind)
	local tierLabel = SummonCutsceneRules.RarityLabel(r)

	if kind == "GILDED_ANVIL" or kind == "ANVIL_SPARK" then
		return {
			Mode = "GILDED_ANVIL",
			Primary = Color3.fromRGB(255, 214, 112),
			Secondary = Color3.fromRGB(255, 148, 48),
			Rim = Color3.fromRGB(255, 246, 204),
			PortalCore = Color3.fromRGB(255, 196, 84),
			LightningColor = Color3.fromRGB(255, 232, 152),
			Eyebrow = if kind == "ANVIL_SPARK"
				then "THE GILDED ANVIL • SPARK MANIFESTED"
				else "THE GILDED ANVIL • GILDFORGED ASCENSION",
			TierLabel = "GILDFORGED • TIER VIII",
			WalkDuration = SummonCutsceneRules.WALK_DURATION,
			WalkDistance = SummonCutsceneRules.WALK_DISTANCE,
			PoseDuration = SummonCutsceneRules.POSE_DURATION,
			IsPremium = true,
		}
	elseif kind == "TREASURY" then
		return {
			Mode = "TREASURY",
			Primary = Color3.fromRGB(255, 214, 96),
			Secondary = Color3.fromRGB(118, 218, 255),
			Rim = Color3.fromRGB(255, 245, 198),
			PortalCore = Color3.fromRGB(255, 206, 86),
			LightningColor = Color3.fromRGB(255, 236, 168),
			Eyebrow = "SOVEREIGN TREASURY • ROYAL BESTOWAL",
			TierLabel = "TREASURY GRANT",
			WalkDuration = 0,
			WalkDistance = 0,
			PoseDuration = SummonCutsceneRules.POSE_DURATION,
			IsPremium = true,
		}
	elseif kind == "GILDED_MIRROR" or kind == "MIRROR_SPARK" then
		local primary = Color3.fromRGB(255, 218, 122)
		local secondary = Color3.fromRGB(238, 92, 136)
		if r >= 11 then
			secondary = Color3.fromRGB(255, 118, 158)
		elseif r == 10 then
			secondary = Color3.fromRGB(255, 242, 186)
		elseif r == 9 then
			secondary = Color3.fromRGB(255, 198, 72)
		elseif r == 8 then
			secondary = Color3.fromRGB(194, 132, 255)
		end
		return {
			Mode = "GILDED_MIRROR",
			Primary = primary,
			Secondary = secondary,
			Rim = Color3.fromRGB(255, 248, 216),
			PortalCore = Color3.fromRGB(255, 224, 148),
			LightningColor = secondary,
			Eyebrow = if kind == "MIRROR_SPARK"
				then "THE GILDED MIRROR • SPARK CLAIMED"
				else "THE GILDED MIRROR • REFLECTION SHATTERED",
			TierLabel = tierLabel,
			WalkDuration = SummonCutsceneRules.WALK_DURATION,
			WalkDistance = SummonCutsceneRules.WALK_DISTANCE,
			PoseDuration = SummonCutsceneRules.POSE_DURATION,
			IsPremium = true,
		}
	elseif kind == "STAR_PACK" then
		local secondary = if r >= 7 then Color3.fromRGB(255, 126, 158) else Color3.fromRGB(168, 222, 255)
		return {
			Mode = "STAR_PACK",
			Primary = Color3.fromRGB(255, 216, 102),
			Secondary = secondary,
			Rim = Color3.fromRGB(255, 246, 196),
			PortalCore = Color3.fromRGB(255, 226, 134),
			LightningColor = secondary,
			Eyebrow = "STAR'S ARRIVAL • CELESTIAL MANIFESTATION",
			TierLabel = tierLabel,
			WalkDuration = SummonCutsceneRules.WALK_DURATION,
			WalkDistance = SummonCutsceneRules.WALK_DISTANCE,
			PoseDuration = SummonCutsceneRules.POSE_DURATION,
			IsPremium = true,
		}
	elseif r >= 7 then
		return {
			Mode = "MYTHICAL",
			Primary = Color3.fromRGB(246, 74, 110),
			Secondary = Color3.fromRGB(255, 224, 170),
			Rim = Color3.fromRGB(255, 120, 142),
			PortalCore = Color3.fromRGB(255, 86, 118),
			LightningColor = Color3.fromRGB(255, 218, 168),
			Eyebrow = "MYTHIC AWAKENING • RIFT BREACHED",
			TierLabel = tierLabel,
			WalkDuration = SummonCutsceneRules.WALK_DURATION,
			WalkDistance = SummonCutsceneRules.WALK_DISTANCE,
			PoseDuration = SummonCutsceneRules.POSE_DURATION,
			IsPremium = false,
		}
	elseif r == 4 or r == 5 then
		-- Superior / Legendary arrivals (GLIMPSE when new, POSE for a Legendary repeat) on the gold-portal set piece.
		local legendary = r == 5
		local discovery = if isNew == false then "RIFT ANSWERED" else "FIRST DISCOVERY"
		return {
			Mode = "LEGENDARY",
			Primary = if legendary then Color3.fromRGB(255, 160, 50) else Color3.fromRGB(176, 104, 255),
			Secondary = if legendary then Color3.fromRGB(255, 226, 168) else Color3.fromRGB(226, 204, 255),
			Rim = if legendary then Color3.fromRGB(255, 196, 120) else Color3.fromRGB(206, 160, 255),
			PortalCore = if legendary then Color3.fromRGB(255, 176, 80) else Color3.fromRGB(190, 128, 255),
			LightningColor = if legendary then Color3.fromRGB(255, 220, 160) else Color3.fromRGB(220, 196, 255),
			Eyebrow = (if legendary then "LEGENDARY ARRIVAL • " else "SUPERIOR ARRIVAL • ") .. discovery,
			TierLabel = tierLabel,
			WalkDuration = SummonCutsceneRules.WALK_DURATION,
			WalkDistance = SummonCutsceneRules.WALK_DISTANCE,
			PoseDuration = SummonCutsceneRules.POSE_DURATION,
			IsPremium = false,
		}
	end

	return {
		Mode = "LEGENDARY",
		Primary = Color3.fromRGB(255, 200, 72),
		Secondary = Color3.fromRGB(255, 244, 194),
		Rim = Color3.fromRGB(255, 168, 42),
		PortalCore = Color3.fromRGB(255, 210, 96),
		LightningColor = Color3.fromRGB(255, 240, 176),
		Eyebrow = "EXALTED ARRIVAL • PORTAL UNSEALED",
		TierLabel = tierLabel,
		WalkDuration = SummonCutsceneRules.WALK_DURATION,
		WalkDistance = SummonCutsceneRules.WALK_DISTANCE,
		PoseDuration = SummonCutsceneRules.POSE_DURATION,
		IsPremium = false,
	}
end

local ARCHETYPE_TO_WEAPON: { [string]: string } = {
	Vanguard = "SWORD_SHIELD",
	Striker = "DAGGERS",
	Marksman = "BOW",
	Berserker = "AXE",
	Scholar = "STAFF",
	Healer = "TOME",
}

local WEAPON_TO_ARCHETYPE: { [string]: string } = {
	SWORD_SHIELD = "Vanguard",
	DAGGERS = "Striker",
	BOW = "Marksman",
	AXE = "Berserker",
	STAFF = "Scholar",
	TOME = "Healer",
}

local ARCHETYPE_PRESENTATIONS: { [string]: ArchetypePresentation } = {
	Vanguard = {
		Archetype = "Vanguard",
		WeaponType = "SWORD_SHIELD",
		SplashSubtitle = "VANGUARD • IRON BASTION",
		VfxStyle = "BASTION",
		CameraOffset = { 2.2, 3.1, 10.2 },
		LookOffset = { 0, 3.2, 5.0 },
	},
	Striker = {
		Archetype = "Striker",
		WeaponType = "DAGGERS",
		SplashSubtitle = "STRIKER • SHADOWBLADE",
		VfxStyle = "TWIN_SLASH",
		CameraOffset = { -2.3, 2.5, 9.5 },
		LookOffset = { 0, 3.0, 5.0 },
	},
	Marksman = {
		Archetype = "Marksman",
		WeaponType = "BOW",
		SplashSubtitle = "MARKSMAN • ASTRAL DEADEYE",
		VfxStyle = "STAR_ARROW",
		CameraOffset = { 2.8, 3.7, 9.8 },
		LookOffset = { -0.2, 3.8, 5.0 },
	},
	Berserker = {
		Archetype = "Berserker",
		WeaponType = "AXE",
		SplashSubtitle = "BERSERKER • EARTHSHAKER",
		VfxStyle = "EARTH_SLAM",
		CameraOffset = { 1.9, 2.3, 9.9 },
		LookOffset = { 0, 4.0, 5.0 },
	},
	Scholar = {
		Archetype = "Scholar",
		WeaponType = "STAFF",
		SplashSubtitle = "SCHOLAR • ARCANE CONDUIT",
		VfxStyle = "ARCANE_ORBIT",
		CameraOffset = { 2.1, 3.6, 11.0 },
		LookOffset = { 0, 4.4, 5.0 },
	},
	Healer = {
		Archetype = "Healer",
		WeaponType = "TOME",
		SplashSubtitle = "HEALER • SERAPHIC SANCTUARY",
		VfxStyle = "SANCTUARY_HALO",
		CameraOffset = { -1.9, 3.9, 10.3 },
		LookOffset = { 0, 4.1, 5.0 },
	},
}

-- Resolves canonical (archetype, weaponType) from a hero instance or catalog seed without misrouting non-Marksmen to BOW.
function SummonCutsceneRules.ResolveArchetypeAndWeapon(heroItem: any, seed: any?): (string, string)
	local rawArchetype: string? = nil
	if type(heroItem) == "table" and type(heroItem.Archetype) == "string" then
		rawArchetype = heroItem.Archetype
	elseif type(seed) == "table" and type(seed.Archetype) == "string" then
		rawArchetype = seed.Archetype
	end

	local rawWeapon: string? = nil
	if type(heroItem) == "table" and type(heroItem.WeaponType) == "string" then
		rawWeapon = heroItem.WeaponType
	elseif type(seed) == "table" and type(seed.WeaponType) == "string" then
		rawWeapon = seed.WeaponType
	elseif type(seed) == "table" and type(seed.Role) == "string" then
		rawWeapon = seed.Role
	end

	if rawArchetype and ARCHETYPE_TO_WEAPON[rawArchetype] then
		return rawArchetype, ARCHETYPE_TO_WEAPON[rawArchetype]
	end
	if rawWeapon and WEAPON_TO_ARCHETYPE[rawWeapon] then
		return WEAPON_TO_ARCHETYPE[rawWeapon], rawWeapon
	end
	if rawWeapon and ARCHETYPE_TO_WEAPON[rawWeapon] then
		return rawWeapon, ARCHETYPE_TO_WEAPON[rawWeapon]
	end
	return "Marksman", "BOW"
end

-- Returns archetype-specific camera framing, splash subtitle, and 3D PoseHit VFX style.
function SummonCutsceneRules.ResolveArchetypePresentation(archetypeOrWeapon: string?): ArchetypePresentation
	if type(archetypeOrWeapon) == "string" then
		local direct = ARCHETYPE_PRESENTATIONS[archetypeOrWeapon]
		if direct then
			return direct
		end
		local mapped = WEAPON_TO_ARCHETYPE[archetypeOrWeapon]
		if mapped and ARCHETYPE_PRESENTATIONS[mapped] then
			return ARCHETYPE_PRESENTATIONS[mapped]
		end
	end
	return ARCHETYPE_PRESENTATIONS.Marksman
end

-- Selects the showcase Gildforged relic for the 3D Forge Ascension: prioritizes Focus type, then highest tier/power.
function SummonCutsceneRules.SelectShowcaseArtifact(artifacts: { any }, focusType: string?): (any?, number)
	if #artifacts == 0 then
		return nil, 0
	end
	local bestIdx = 1
	local bestScore = -1
	for i, art in ipairs(artifacts) do
		local matchesFocus = focusType ~= nil and type(art) == "table" and art.Type == focusType
		local r = itemRarity(art)
		local p = itemPower(art)
		local score = (if matchesFocus then 1_000_000 else 0) + r * 10_000 + p
		if score > bestScore then
			bestScore = score
			bestIdx = i
		end
	end
	return artifacts[bestIdx], bestIdx
end

-- Collects all owned TemplateIds from a profile.Heroes or profile.Artifacts dictionary without mutating it.
function SummonCutsceneRules.CollectOwnedTemplates(collectionTable: { [string]: any }?): { [string]: boolean }
	local owned: { [string]: boolean } = {}
	if type(collectionTable) ~= "table" then
		return owned
	end
	for _, entry in pairs(collectionTable) do
		if type(entry) == "table" and type(entry.TemplateId) == "string" then
			owned[entry.TemplateId] = true
		end
	end
	return owned
end

-- Builds a UUID -> true map of newly unlocked templates against `ownedBefore` without mutating saved entries.
function SummonCutsceneRules.StampNewMap(ownedBefore: { [string]: boolean }, grantedItems: { any }): { [string]: boolean }
	local newMap: { [string]: boolean } = {}
	local seen: { [string]: boolean } = {}
	for k, v in pairs(ownedBefore) do
		if v then
			seen[k] = true
		end
	end
	for _, item in ipairs(grantedItems) do
		if type(item) == "table" and type(item.TemplateId) == "string" and type(item.UUID) == "string" then
			if not seen[item.TemplateId] then
				seen[item.TemplateId] = true
				newMap[item.UUID] = true
			end
		end
	end
	return newMap
end

return SummonCutsceneRules
