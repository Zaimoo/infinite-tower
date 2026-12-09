--!strict
-- ReplicatedStorage/Shared/Config/RelicConfig.luau
-- Relics, the contested tower loot (GDD §5.5).
--
-- Four base tiers define the hauling rules and the payouts for drops that use a base tier directly.
--   Tier 1 Mana Geode (anything), Tier 2 Cursed Urn (anything), Tier 3 Abyssal Core (camp Elites only),
--   Tier 4 Calamity Heart (Alphas and Biome Bosses only). Drop chances live in TowerFloorConfig.RelicDrops.
-- Each biome gives the four tiers its own appearance and payout.

export type Payout = { Gems: number, Gold: number, PromotionStones: number }

export type RelicSpec = {
	TierId: string, -- this relic's id (a base tier id or a biome relic id)
	BaseTierId: string, -- MANA_GEODE, CURSED_URN, ABYSSAL_CORE or CALAMITY_HEART
	BiomeTier: number, -- 1..4, matching the base tier
	BiomeIndex: number?, -- 1..10 for biome relics, nil for the base tiers
	DisplayName: string,
	Rarity: string,
	Color: Color3,
	VisualDescription: string,
	WalkSpeedPenalty: number,
	SpeedPenalty: number,
	DisableJump: boolean,
	DespawnSeconds: number,
	InitialLockSeconds: number,
	GoldValue: number,
	GemValue: number,
	Payout: Payout,
	ReanchoredPayout: Payout?, -- economy Step 9 (GemReanchor), biome relics only
}

export type BiomeConfig = {
	Name: string,
	FloorRange: { number },
	DropTable: { string }, -- relic ids by tier, 1..4
}

local EconomyTuning = require(script.Parent.EconomyTuning)
local RelicConfig: any = {}

local function baseTier(spec: any): RelicSpec
	spec.BaseTierId = spec.TierId
	spec.SpeedPenalty = spec.WalkSpeedPenalty
	spec.GoldValue = spec.Payout.Gold
	spec.GemValue = spec.Payout.Gems
	return table.freeze(spec) :: any
end

RelicConfig.MANA_GEODE = baseTier({
	TierId = "MANA_GEODE",
	BiomeTier = 1,
	DisplayName = "Mana Geode",
	Rarity = "Common",
	Color = Color3.fromRGB(65, 210, 255),
	VisualDescription = "A cracked rock shell with cyan crystals bursting from the cavity.",
	WalkSpeedPenalty = 0.15,
	DisableJump = false,
	DespawnSeconds = 90,
	InitialLockSeconds = 0, -- no spawn seal: anyone may carry it at once
	Payout = { Gems = 100, Gold = 250, PromotionStones = 0 },
})

RelicConfig.CURSED_URN = baseTier({
	TierId = "CURSED_URN",
	BiomeTier = 2,
	DisplayName = "Cursed Urn",
	Rarity = "Rare",
	Color = Color3.fromRGB(255, 165, 45),
	VisualDescription = "A bronze amphora with glowing rune bands, iron straps and a sealed lid.",
	WalkSpeedPenalty = 0.25,
	DisableJump = false,
	DespawnSeconds = 120,
	InitialLockSeconds = 0, -- no spawn seal: anyone may carry it at once
	Payout = { Gems = 300, Gold = 1200, PromotionStones = 1 },
})

RelicConfig.ABYSSAL_CORE = baseTier({
	TierId = "ABYSSAL_CORE",
	BiomeTier = 3,
	DisplayName = "Abyssal Core",
	Rarity = "Elite Exclusive",
	Color = Color3.fromRGB(190, 65, 255),
	VisualDescription = "A violet void nucleus in a glass shell, crossed orbit rings and an obsidian cage.",
	WalkSpeedPenalty = 0.35,
	DisableJump = true,
	DespawnSeconds = 150,
	InitialLockSeconds = 5.0,
	Payout = { Gems = 1000, Gold = 4000, PromotionStones = 2 },
})

RelicConfig.CALAMITY_HEART = baseTier({
	TierId = "CALAMITY_HEART",
	BiomeTier = 4,
	DisplayName = "The Calamity Heart",
	Rarity = "Alpha Exclusive",
	Color = Color3.fromRGB(255, 30, 65),
	VisualDescription = "A crimson heart with arteries, dark veins and jagged crystal growths.",
	WalkSpeedPenalty = 0.45,
	DisableJump = true,
	DespawnSeconds = 180,
	InitialLockSeconds = 15.0,
	Payout = { Gems = 5000, Gold = 15000, PromotionStones = 5 },
})

RelicConfig.BaseTiers = table.freeze({ "MANA_GEODE", "CURSED_URN", "ABYSSAL_CORE", "CALAMITY_HEART" })

-- Relic Satchel hauling constants (docs/relic-satchel-plan.md).
-- Capacity grows 1..6 via the Fortress Tree's Satchel branch; carried relics stack on the Master's back.
RelicConfig.Satchel = table.freeze({
	BaseCapacity = 1,
	MaxCapacity = 6,
	ExtraPenaltyPerRelic = 0.05, -- extra walk speed penalty per relic beyond the first
	MinSpeedMultiplier = 0.35, -- floor on walk speed multiplier regardless of stack size
	StackBaseY = 1.2, -- studs above HumanoidRootPart for the first carried relic
	StackStepY = 1.45, -- vertical step per additional carried relic on the back (avoids model clipping at 0.55 scale)
	StackBackZ = 1.4, -- studs behind HumanoidRootPart (+Z is behind the character)
	CarriedScale = 0.55, -- client model scale while stacked on the back so 6 fit cleanly
	BillboardMaxDistance = 420, -- covers a full tower floor room
	MinGlowBrightness = 0.8,
	MaxGlowBrightness = 3.2,
	MinGlowRange = 10,
	MaxGlowRange = 24,
})

-- Biome skins, in tier order: Geode, Urn, Core, Heart. { Name, Color, Description }.
type Skin = { string | Color3 }
local BIOMES: { { Key: string, Name: string, Floors: { number }, Skins: { Skin } } } = {
	{ Key = "VERDANT", Name = "Verdant Ruins", Floors = { 1, 5 }, Skins = {
		{ "Overgrown Moss Geode", Color3.fromRGB(75, 181, 67), "A stone shell split open, green crystals tangled in moss." },
		{ "Cursed Verdant Urn", Color3.fromRGB(100, 160, 80), "A clay amphora wrapped in vines, its chained lid pulsing weakly." },
		{ "Rootbound Earth Core", Color3.fromRGB(180, 140, 60), "Compressed soil and root fibre caged in gold filigree." },
		{ "Heart of the Mossbound", Color3.fromRGB(220, 160, 50), "A living heart of amber sap and stone, beating through the moss." },
	} },
	{ Key = "FUNGAL", Name = "Fungal Hollow", Floors = { 6, 10 }, Skins = {
		{ "Bioluminescent Spore Geode", Color3.fromRGB(120, 230, 200), "A puffball husk packed with glowing teal spores." },
		{ "Mycelial Urn", Color3.fromRGB(170, 120, 220), "A pot laced with pale mycelium threads that creep over the lid." },
		{ "Hollowroot Spore Core", Color3.fromRGB(200, 90, 230), "A violet spore cluster suspended in a cage of rotted root." },
		{ "Heart of the Spore Matriarch", Color3.fromRGB(240, 110, 200), "A pulsing fungal heart crowned with morel ridges." },
	} },
	{ Key = "ASHEN", Name = "Ashen Dunes", Floors = { 11, 15 }, Skins = {
		{ "Vitrified Glass Geode", Color3.fromRGB(255, 200, 120), "Sand fused to amber glass by lightning, still warm." },
		{ "Sun-Scorched Urn", Color3.fromRGB(230, 140, 60), "A caravan urn blackened by the sun, sealed with tar." },
		{ "Sandstorm Core", Color3.fromRGB(255, 170, 40), "A whirling knot of sand held in a sandstone cage." },
		{ "Heart of the Sandstone Colossus", Color3.fromRGB(255, 120, 40), "A magma-veined heart carved from desert stone." },
	} },
	{ Key = "FROZEN", Name = "Frozen Citadel", Floors = { 16, 20 }, Skins = {
		{ "Rimefrost Geode", Color3.fromRGB(170, 230, 255), "A frost-rimed stone bursting with pale ice crystals." },
		{ "Glacial Urn", Color3.fromRGB(120, 190, 255), "An urn of blue ice, its runes frozen mid-glow." },
		{ "Permafrost Core", Color3.fromRGB(90, 160, 255), "A sphere of ancient ice that never melts, caged in iron." },
		{ "Heart of the Frostbound King", Color3.fromRGB(200, 240, 255), "A crowned heart of glacier glass, beating slow and cold." },
	} },
	{ Key = "INFERNAL", Name = "Infernal Foundry", Floors = { 21, 25 }, Skins = {
		{ "Slag Iron Geode", Color3.fromRGB(255, 120, 50), "A crust of cooled slag cracked over molten orange crystal." },
		{ "Ashen Crucible Urn", Color3.fromRGB(230, 90, 40), "A smelting crucible sealed with riveted iron, still glowing." },
		{ "Molten Reactor Core", Color3.fromRGB(255, 80, 20), "A churning ball of molten metal inside a furnace cage." },
		{ "Heart of the Ember Titan", Color3.fromRGB(255, 60, 30), "An anvil-forged heart pumping liquid fire." },
	} },
	{ Key = "THUNDER", Name = "Thunder Highlands", Floors = { 26, 30 }, Skins = {
		{ "Fulgurite Geode", Color3.fromRGB(150, 200, 255), "Lightning-glass spikes erupting from a scorched stone." },
		{ "Storm-Charged Urn", Color3.fromRGB(110, 170, 255), "A highland urn that crackles with trapped static." },
		{ "Lightning Nexus Core", Color3.fromRGB(180, 140, 255), "A bolt of lightning knotted into a sphere, caged in copper." },
		{ "Heart of the Storm Roc", Color3.fromRGB(230, 230, 120), "A feathered thunderheart that flashes with every beat." },
	} },
	{ Key = "CORRUPTED", Name = "Corrupted Grove", Floors = { 31, 35 }, Skins = {
		{ "Blightroot Geode", Color3.fromRGB(150, 200, 60), "A diseased knot of wood split open over sickly green crystal." },
		{ "Rotbloom Urn", Color3.fromRGB(170, 90, 140), "An urn choked by a rotting flower that breathes spores." },
		{ "Heartrot Core", Color3.fromRGB(120, 200, 40), "A blighted seed pod oozing green ichor inside a thorn cage." },
		{ "Heart of the Blight Sovereign", Color3.fromRGB(180, 230, 60), "A heart of twisted briar, weeping blight with every beat." },
	} },
	{ Key = "SUNKEN", Name = "Sunken Sanctuary", Floors = { 36, 40 }, Skins = {
		{ "Drowned Pearl Geode", Color3.fromRGB(120, 230, 230), "A barnacled stone opened on a cluster of sea-pearls." },
		{ "Tidebound Urn", Color3.fromRGB(60, 170, 200), "A temple urn crusted with coral, water still sloshing inside." },
		{ "Coral Abyss Core", Color3.fromRGB(40, 140, 220), "A deep-sea light trapped in a cage of living coral." },
		{ "Heart of the Tidal Leviathan", Color3.fromRGB(80, 220, 255), "A scaled heart that pulses like a tide." },
	} },
	{ Key = "ASTRAL", Name = "Astral Archives", Floors = { 41, 45 }, Skins = {
		{ "Aether Glass Geode", Color3.fromRGB(190, 170, 255), "A stone shell holding starlit aether glass." },
		{ "Phase-Shift Urn", Color3.fromRGB(150, 130, 255), "An archive urn that flickers half out of the world." },
		{ "Nexus Singularity Core", Color3.fromRGB(120, 90, 255), "A pinpoint singularity orbited by tiny rune rings." },
		{ "Heart of the Rift Warden", Color3.fromRGB(230, 200, 255), "A heart bound in astrolabe rings, ticking like a clock." },
	} },
	{ Key = "THRONE", Name = "Abyssal Throne", Floors = { 46, 50 }, Skins = { -- not "ABYSSAL": ABYSSAL_CORE is a base tier
		{ "Abyssal Trench Geode", Color3.fromRGB(200, 60, 90), "Black rock split over blood-red abyssal crystal." },
		{ "Sovereign's Cursed Urn", Color3.fromRGB(170, 30, 60), "A throne-room urn sealed with chains and a crimson sigil." },
		{ "Void Titan Core", Color3.fromRGB(140, 20, 200), "A shard of the void itself, howling inside an obsidian cage." },
		{ "Heart of the Crimson Overlord", Color3.fromRGB(255, 20, 50), "The Overlord's crowned heart, burning crimson." },
	} },
}

-- Gold, Gems and Promotion Stones by biome and tier (Geode, Urn, Core, Heart).
local BIOME_PAYOUTS = {
	{ { 325, 94, 0 }, { 625, 139, 0 }, { 950, 344, 0 }, { 1300, 650, 0 } }, -- Verdant Ruins
	{ { 1450, 102, 0 }, { 1950, 152, 1 }, { 2500, 367, 1 }, { 3100, 750, 1 } }, -- Fungal Hollow
	{ { 3400, 110, 0 }, { 4500, 165, 1 }, { 5800, 390, 1 }, { 7500, 850, 2 } }, -- Ashen Dunes
	{ { 9000, 125, 1 }, { 11500, 190, 2 }, { 15000, 435, 2 }, { 19500, 1150, 3 } }, -- Frozen Citadel
	{ { 22000, 140, 1 }, { 27500, 215, 2 }, { 34000, 480, 3 }, { 42000, 1550, 3 } }, -- Infernal Foundry
	{ { 32500, 155, 2 }, { 39000, 240, 3 }, { 46800, 525, 3 }, { 57200, 2100, 4 } }, -- Thunder Highlands
	{ { 65000, 170, 2 }, { 78000, 265, 4 }, { 94250, 570, 4 }, { 113750, 2850, 4 } }, -- Corrupted Grove
	{ { 130000, 185, 3 }, { 152750, 290, 4 }, { 178750, 615, 4 }, { 208000, 3850, 5 } }, -- Sunken Sanctuary
	{ { 240500, 200, 3 }, { 279500, 315, 4 }, { 325000, 660, 5 }, { 377000, 5200, 5 } }, -- Astral Archives
	{ { 435500, 215, 4 }, { 507000, 340, 5 }, { 585000, 705, 5 }, { 715000, 7000, 6 } }, -- Abyssal Throne
}

-- Economy Step 9 (E3, EconomyTuning GemReanchor): the econ model's `proposed_relics`. Relic Gems drop to about a
-- tenth (Gems move into first clears and quests) and the Gold curve compresses from 474x to 149x over the tower.
local REANCHORED_PAYOUTS = {
	{ { 325, 10, 0 }, { 625, 18, 0 }, { 950, 60, 0 }, { 1300, 180, 0 } },
	{ { 850, 12, 0 }, { 1350, 22, 0 }, { 1900, 75, 1 }, { 2600, 220, 1 } },
	{ { 1800, 14, 0 }, { 2700, 26, 1 }, { 3800, 90, 1 }, { 5200, 260, 1 } },
	{ { 3800, 16, 0 }, { 5400, 30, 1 }, { 7600, 110, 1 }, { 10500, 310, 2 } },
	{ { 7500, 18, 0 }, { 10500, 35, 1 }, { 14500, 130, 2 }, { 20000, 370, 2 } },
	{ { 14000, 20, 1 }, { 19000, 40, 1 }, { 26000, 155, 2 }, { 36000, 440, 3 } },
	{ { 25000, 23, 1 }, { 34000, 46, 2 }, { 46000, 185, 2 }, { 64000, 520, 3 } },
	{ { 44000, 26, 1 }, { 58000, 52, 2 }, { 78000, 220, 3 }, { 108000, 620, 3 } },
	{ { 75000, 30, 1 }, { 98000, 60, 2 }, { 132000, 260, 3 }, { 182000, 740, 4 } },
	{ { 125000, 34, 2 }, { 162000, 68, 3 }, { 218000, 310, 4 }, { 300000, 880, 4 } },
}

local TIER_SUFFIX = { "GEODE", "URN", "CORE", "HEART" }

RelicConfig.Biomes = {} :: { BiomeConfig }
RelicConfig.Items = {} :: { [string]: RelicSpec }

for biomeIndex, biome in ipairs(BIOMES) do
	local dropTable = {}
	for tier, skin in ipairs(biome.Skins) do
		local id = biome.Key .. "_" .. TIER_SUFFIX[tier]
		assert(RelicConfig[id] == nil and RelicConfig.Items[id] == nil, "Relic id collides with an existing relic: " .. id)
		local item = table.clone(RelicConfig[RelicConfig.BaseTiers[tier]]) :: any
		item.TierId = id
		item.BiomeIndex = biomeIndex
		item.DisplayName = skin[1] :: string
		item.Color = skin[2] :: Color3
		item.VisualDescription = skin[3] :: string
		local payout = BIOME_PAYOUTS[biomeIndex][tier]
		item.Payout = table.freeze({ Gold = payout[1], Gems = payout[2], PromotionStones = payout[3] })
		local reanchored = REANCHORED_PAYOUTS[biomeIndex][tier]
		item.ReanchoredPayout = table.freeze({ Gold = reanchored[1], Gems = reanchored[2], PromotionStones = reanchored[3] })
		item.GoldValue = item.Payout.Gold
		item.GemValue = item.Payout.Gems
		RelicConfig.Items[id] = table.freeze(item)
		table.insert(dropTable, id)
	end
	table.insert(RelicConfig.Biomes, table.freeze({ Name = biome.Name, FloorRange = biome.Floors, DropTable = table.freeze(dropTable) }))
end
table.freeze(RelicConfig.Biomes)
table.freeze(RelicConfig.Items)

-- Direct lookup by id: RelicConfig[itemId].
for id, item in pairs(RelicConfig.Items) do
	RelicConfig[id] = item
end

-- The biome whose floors include floorId (1..50), or nil.
function RelicConfig.GetBiomeForFloor(floorId: number): BiomeConfig?
	for _, biome in ipairs(RelicConfig.Biomes) do
		if floorId >= biome.FloorRange[1] and floorId <= biome.FloorRange[2] then
			return biome
		end
	end
	return nil
end

-- What a relic pays when banked, before floor scaling: the re-anchored table while EconomyTuning GemReanchor is on
-- (biome relics only), else its Payout.
function RelicConfig.PayoutOf(spec: any): any
	if spec and spec.ReanchoredPayout and EconomyTuning.Read("GemReanchor") == true then
		return spec.ReanchoredPayout
	end
	return spec.Payout
end

-- While GemReanchor is on, biome relic Gems are multiplied by their biome's scale: generous in the first biomes for new
-- Masters, tapering toward the top. It steps once per biome, so a relic never pays fewer Gems than the same tier one
-- floor lower (tests/tower-rework.spec.luau checks every floor). Floor 50 drop odds are trimmed to match (TowerFloorConfig.RelicDrops).
RelicConfig.ReanchorGemScaleByBiome = table.freeze({ 3.50, 3.28, 3.06, 2.83, 2.61, 2.39, 2.17, 1.94, 1.72, 1.51 })

local function biomeOfFloor(floor: any): number
	if type(floor) ~= "number" or floor ~= floor or floor < 1 then return 1 end
	return math.clamp(math.ceil(math.min(floor, 50) / 5), 1, #RelicConfig.ReanchorGemScaleByBiome)
end

-- The Gem multiplier for one relic (on top of floor scaling). 1 unless GemReanchor is on and it is a biome relic.
-- `highestClearedFloor` is the banking Master's: a Master who has climbed past the relic's biome is paid their own
-- biome's scale, so strong Masters gain nothing from the newcomer boost by farming low floors. Omit it for the
-- relic's own value (billboards, duel prizes).
function RelicConfig.GemScale(spec: any, highestClearedFloor: number?): number
	if not (spec and spec.ReanchoredPayout and spec.BiomeIndex) or EconomyTuning.Read("GemReanchor") ~= true then
		return 1
	end
	local biome = math.max(spec.BiomeIndex, if highestClearedFloor ~= nil then biomeOfFloor(highestClearedFloor) else 1)
	return RelicConfig.ReanchorGemScaleByBiome[biome] * EconomyTuning.Read("ReanchorGemScale")
end

function RelicConfig.GetItem(itemId: string): RelicSpec?
	return RelicConfig.Items[itemId] or RelicConfig[itemId]
end

function RelicConfig.GetBiomeRelics(biomeIndex: number): { RelicSpec }
	local biome = RelicConfig.Biomes[biomeIndex]
	local relics = {}
	for _, relicId in ipairs(biome and biome.DropTable or {}) do
		table.insert(relics, RelicConfig.Items[relicId])
	end
	return relics
end

return RelicConfig
