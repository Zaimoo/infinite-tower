--!strict
-- ServerScriptService/Core/DataManager.server.luau
-- Authoritative Player Profile Schema, Session Locking, Gacha, Synthesis, Promotion & Tycoon Actions

print("[DataManager] SCRIPT STARTED EXECUTING")
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local PolicyService = game:GetService("PolicyService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local HeroCatalog = require(Shared:WaitForChild("Config"):WaitForChild("HeroCatalog"))
local FacilityConfig = require(Shared:WaitForChild("Config"):WaitForChild("FacilityConfig"))
local StatFormulas = require(Shared:WaitForChild("Util"):WaitForChild("StatFormulas"))
local ProfileDelta = require(Shared:WaitForChild("Util"):WaitForChild("ProfileDelta"))
local PitService = require(script.Parent:WaitForChild("PitService"))
local OfflineRewardService = require(script.Parent:WaitForChild("OfflineRewardService"))
local ArtifactCatalog = require(Shared:WaitForChild("Config"):WaitForChild("ArtifactCatalog"))
local StatBalance = require(Shared:WaitForChild("Config"):WaitForChild("StatBalance"))
local TowerHardcore = require(Shared:WaitForChild("Config"):WaitForChild("TowerHardcoreConfig"))
local TowerProgress = require(Shared:WaitForChild("Util"):WaitForChild("TowerProgress"))
local TowerRun = require(Shared.Util.TowerRun)
local FortressTree = require(Shared:WaitForChild("Util"):WaitForChild("FortressTree"))
local InventoryCapacity = require(Shared:WaitForChild("Util"):WaitForChild("InventoryCapacity"))
local SummonLuck = require(Shared:WaitForChild("Util"):WaitForChild("SummonLuck"))
local SummonCutsceneRules = require(Shared:WaitForChild("Util"):WaitForChild("SummonCutsceneRules"))
local MirrorBanner = require(Shared:WaitForChild("Util"):WaitForChild("MirrorBanner"))
local AnvilBanner = require(Shared:WaitForChild("Util"):WaitForChild("AnvilBanner"))
local BannerFairness = require(Shared:WaitForChild("Util"):WaitForChild("BannerFairness"))
local AutoSynthRules = require(Shared:WaitForChild("Util"):WaitForChild("AutoSynthRules"))
local GuardPostIncome = require(Shared:WaitForChild("Util"):WaitForChild("GuardPostIncome"))
local Onboarding = require(Shared:WaitForChild("Util"):WaitForChild("Onboarding"))
local NotorietyRules = require(Shared:WaitForChild("Util"):WaitForChild("NotorietyRules"))
local OnboardingService = require(script.Parent:WaitForChild("OnboardingService"))
local FortressTreeService = require(script.Parent:WaitForChild("FortressTreeService"))
local RewardsService = require(script.Parent:WaitForChild("RewardsService"))
local PotionService = require(script.Parent:WaitForChild("PotionService"))
local RestedXpService = require(script.Parent:WaitForChild("RestedXpService"))
local ReforgeService = require(script.Parent:WaitForChild("ReforgeService"))
local ForgeRollService = require(script.Parent:WaitForChild("ForgeRollService"))
local ForgeRollRules = require(Shared:WaitForChild("Util"):WaitForChild("ForgeRollRules"))
local BattlePassService = require(script.Parent:WaitForChild("BattlePassService"))
local PotionRules = require(Shared:WaitForChild("Util"):WaitForChild("PotionRules"))
local BattlePassRules = require(Shared:WaitForChild("Util"):WaitForChild("BattlePassRules"))
local NewsService = require(script.Parent:WaitForChild("NewsService"))
local AnnouncementService = require(script.Parent:WaitForChild("AnnouncementService"))
-- Economy switchboard (docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md §4): every key defaults to today's live value.
local EconomyTuning = require(script.Parent:WaitForChild("EconomyTuningService")).Start()
local NotorietyService = require(script.Parent:WaitForChild("NotorietyService"))
local RewardRules = require(Shared:WaitForChild("Util"):WaitForChild("RewardRules"))
local ProfileMigrations = require(script.Parent:WaitForChild("ProfileMigrations"))
local ProfilePersistence = require(script.Parent:WaitForChild("ProfilePersistence"))
local ForgeTransactions = require(script.Parent:WaitForChild("ForgeTransactions"))
local TowerFloorService = require(script.Parent:WaitForChild("TowerFloorService"))
local RaidConfig = require(Shared:WaitForChild("Config"):WaitForChild("RaidConfig"))
local TowerFloorConfig = require(Shared:WaitForChild("Config"):WaitForChild("TowerFloorConfig"))
local SettingsConfig = require(Shared:WaitForChild("Config"):WaitForChild("SettingsConfig"))
local forgeTransactions = ForgeTransactions.new({
	Clock = function() return workspace:GetServerTimeNow() end,
	GenerateToken = function() return HttpService:GenerateGUID(false) end,
})

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local TycoonRemotes = Remotes:WaitForChild("TycoonGachaRemotes")
local SyndicateRemotes = Remotes:WaitForChild("SyndicateRemotes")

local RequestSummonFunc = TycoonRemotes:WaitForChild("RequestSummon") :: RemoteFunction
local SynthesizeHeroesFunc = TycoonRemotes:WaitForChild("SynthesizeHeroes") :: RemoteFunction
local PromoteHeroStarFunc = TycoonRemotes:WaitForChild("PromoteHeroStar") :: RemoteFunction
local AssignHeroRoleFunc = TycoonRemotes:WaitForChild("AssignHeroRole") :: RemoteFunction
local FacilityInteractEvent = TycoonRemotes:WaitForChild("FacilityInteract") :: RemoteEvent
local PitRequestFunc = TycoonRemotes:FindFirstChild("PitRequest") :: RemoteFunction?
if not PitRequestFunc then
	PitRequestFunc = Instance.new("RemoteFunction")
	PitRequestFunc.Name = "PitRequest"
	PitRequestFunc.Parent = TycoonRemotes
end

local ProfileDeltaSyncEvent = SyndicateRemotes:WaitForChild("ProfileDeltaSync") :: RemoteEvent
-- A client script that missed the first whole profile (a RemoteEvent fired before any listener is
-- queued for the first listener only) asks for it again here, instead of dropping every delta.
local RequestProfileResyncEvent = SyndicateRemotes:FindFirstChild("RequestProfileResync") :: RemoteEvent
if not RequestProfileResyncEvent then
	RequestProfileResyncEvent = Instance.new("RemoteEvent")
	RequestProfileResyncEvent.Name = "RequestProfileResync"
	RequestProfileResyncEvent.Parent = SyndicateRemotes
end
local PROFILE_RESYNC_COOLDOWN = 5
local lastProfileResync: { [Player]: number } = {}
local SystemToastEvent = SyndicateRemotes:WaitForChild("SystemToast") :: RemoteEvent

local SaveUserSettingsFunc = SyndicateRemotes:FindFirstChild("SaveUserSettings") :: RemoteFunction?
if not SaveUserSettingsFunc then
	SaveUserSettingsFunc = Instance.new("RemoteFunction")
	SaveUserSettingsFunc.Name = "SaveUserSettings"
	SaveUserSettingsFunc.Parent = SyndicateRemotes
end

local lastSettingsSave: { [Player]: number } = {}
local lastSettingsPersist: { [Player]: number } = {}
local SETTINGS_PERSIST_COOLDOWN = 30
local lastSummonRequest: { [Player]: number } = {}
local lastRoleAssign: { [Player]: number } = {}
local paidRandomRestrictedCache: { [Player]: boolean } = {}

local function isPaidRandomRestricted(player: Player): boolean
	if RunService:IsStudio() and workspace:GetAttribute("StudioAllowPaidRandom") == true then
		return false
	end
	local cached = paidRandomRestrictedCache[player]
	if cached ~= nil then
		return cached
	end
	local ok, info = pcall(function()
		return PolicyService:GetPolicyInfoForPlayerAsync(player)
	end)
	local restricted = not ok or (info :: any).ArePaidRandomItemsRestricted == true
	if player.Parent == Players then
		paidRandomRestrictedCache[player] = restricted
	end
	return restricted
end

local function applySettingsAttributes(player: Player, s: SettingsConfig.SettingsState?)
	local clean = s or SettingsConfig.DEFAULTS
	player:SetAttribute("Settings_MasterVolume", clean.Sound)
	player:SetAttribute("Settings_MusicVolume", clean.Music)
	player:SetAttribute("Settings_AmbienceVolume", clean.Ambience)
	player:SetAttribute("Settings_MuteSFX", clean.MuteSFX)
	player:SetAttribute("Settings_MuteMusic", clean.MuteMusic)
	player:SetAttribute("Settings_MuteAmbience", clean.MuteAmbience)
	player:SetAttribute("Settings_FOV", clean.FOV)
	player:SetAttribute("Settings_Brightness", clean.Brightness)
	player:SetAttribute("Settings_GlobalShadows", clean.GlobalShadows)
	player:SetAttribute("Settings_Bloom", clean.Bloom)
	player:SetAttribute("Settings_ColorFX", clean.ColorFX)
	player:SetAttribute("Settings_ShowNotifications", clean.ShowNotifications)
	player:SetAttribute("Settings_ShowNews", clean.ShowNews)
	player:SetAttribute("Settings_DamageNumbers", clean.DamageNumbers)
	player:SetAttribute("Settings_CompactMode", clean.CompactMode)
	player:SetAttribute("Settings_ReduceMotion", clean.ReduceMotion)
	player:SetAttribute("Settings_AlwaysSkillCutscenes", clean.AlwaysSkillCutscenes == true) -- saves from before it: off
	player:SetAttribute("Settings_HighContrast", clean.HighContrast)
	player:SetAttribute("Settings_LivePreview", clean.LivePreview)
	player:SetAttribute("Settings_Scale", clean.Scale)
	player:SetAttribute("Settings_Theme", clean.Theme)
	player:SetAttribute("Settings_Font", clean.Font)
end

local ArtifactRemotes = Remotes:FindFirstChild("ArtifactRemotes")
if not ArtifactRemotes then
	ArtifactRemotes = Instance.new("Folder")
	ArtifactRemotes.Name = "ArtifactRemotes"
	ArtifactRemotes.Parent = Remotes
end

local RequestEquipArtifactFunc = ArtifactRemotes:FindFirstChild("RequestEquipArtifact") :: RemoteFunction?
if not RequestEquipArtifactFunc then
	RequestEquipArtifactFunc = Instance.new("RemoteFunction")
	RequestEquipArtifactFunc.Name = "RequestEquipArtifact"
	RequestEquipArtifactFunc.Parent = ArtifactRemotes
end

local RequestUnequipArtifactFunc = ArtifactRemotes:FindFirstChild("RequestUnequipArtifact") :: RemoteFunction?
if not RequestUnequipArtifactFunc then
	RequestUnequipArtifactFunc = Instance.new("RemoteFunction")
	RequestUnequipArtifactFunc.Name = "RequestUnequipArtifact"
	RequestUnequipArtifactFunc.Parent = ArtifactRemotes
end

local RequestToggleArtifactLockFunc = ArtifactRemotes:FindFirstChild("RequestToggleArtifactLock") :: RemoteFunction?
if not RequestToggleArtifactLockFunc then
	RequestToggleArtifactLockFunc = Instance.new("RemoteFunction")
	RequestToggleArtifactLockFunc.Name = "RequestToggleArtifactLock"
	RequestToggleArtifactLockFunc.Parent = ArtifactRemotes
end

local RequestSellArtifactsFunc = ArtifactRemotes:FindFirstChild("RequestSellArtifacts") :: RemoteFunction?
if not RequestSellArtifactsFunc then
	RequestSellArtifactsFunc = Instance.new("RemoteFunction")
	RequestSellArtifactsFunc.Name = "RequestSellArtifacts"
	RequestSellArtifactsFunc.Parent = ArtifactRemotes
end

local RequestUpgradeArtifactFunc = ArtifactRemotes:FindFirstChild("RequestUpgradeArtifact") :: RemoteFunction?
if not RequestUpgradeArtifactFunc then
	RequestUpgradeArtifactFunc = Instance.new("RemoteFunction")
	RequestUpgradeArtifactFunc.Name = "RequestUpgradeArtifact"
	RequestUpgradeArtifactFunc.Parent = ArtifactRemotes
end

local RequestSummonArtifactFunc = ArtifactRemotes:FindFirstChild("RequestSummonArtifact") :: RemoteFunction?
if not RequestSummonArtifactFunc then
	RequestSummonArtifactFunc = Instance.new("RemoteFunction")
	RequestSummonArtifactFunc.Name = "RequestSummonArtifact"
	RequestSummonArtifactFunc.Parent = ArtifactRemotes
end

local ForgeWorkbenchRequest = ArtifactRemotes:FindFirstChild("ForgeWorkbenchRequest") :: RemoteFunction?
if not ForgeWorkbenchRequest then
	ForgeWorkbenchRequest = Instance.new("RemoteFunction")
	ForgeWorkbenchRequest.Name = "ForgeWorkbenchRequest"
	ForgeWorkbenchRequest.Parent = ArtifactRemotes
end

-- Phase 4 progression remotes: the Fortress Tree purchase and the onboarding goal tracker.
local ProgressionRemotes = Remotes:FindFirstChild("ProgressionRemotes")
if not ProgressionRemotes then
	ProgressionRemotes = Instance.new("Folder")
	ProgressionRemotes.Name = "ProgressionRemotes"
	ProgressionRemotes.Parent = Remotes
end
local function progressionRemote(name: string, className: string): Instance
	local existing = (ProgressionRemotes :: Instance):FindFirstChild(name)
	if existing then return existing end
	local remote = Instance.new(className)
	remote.Name = name
	remote.Parent = ProgressionRemotes
	return remote
end
local UnlockTreeNodeFunc = progressionRemote("UnlockTreeNode", "RemoteFunction") :: RemoteFunction
local OnboardingSyncEvent = progressionRemote("OnboardingSync", "RemoteEvent") :: RemoteEvent
-- The Gilded Mirror's Spark: spend one banked pick on any of the five mirror heroes.
local ClaimMirrorSparkFunc = progressionRemote("ClaimMirrorSpark", "RemoteFunction") :: RemoteFunction
-- Call of the Rift's Wishlist Spark (economy Step 10): ("SET", heroId) picks the wishlist hero, ("CLAIM") spends a pick.
local WishlistSparkFunc = progressionRemote("WishlistSpark", "RemoteFunction") :: RemoteFunction
-- The Gilded Anvil (Tier-8 Gildforged relics): Focus pick, Spark claim, and pack reveal notification.
local SetAnvilFocusFunc = progressionRemote("SetAnvilFocus", "RemoteFunction") :: RemoteFunction
local ClaimAnvilSparkFunc = progressionRemote("ClaimAnvilSpark", "RemoteFunction") :: RemoteFunction
local AnvilRevealEvent = progressionRemote("AnvilReveal", "RemoteEvent") :: RemoteEvent
local PremiumPackRevealEvent = progressionRemote("PremiumPackReveal", "RemoteEvent") :: RemoteEvent

--============================================================================
-- 1. EXPORTED TYPE DEFINITIONS
--============================================================================

export type HeroArchetype = "Vanguard" | "Striker" | "Marksman" | "Berserker" | "Healer" | "Scholar"

export type HeroAssignment =
	"BENCHED"
	| "SQUAD_SLOT_1"
	| "SQUAD_SLOT_2"
	| "SQUAD_SLOT_3"
	| "SQUAD_SLOT_4"
	| "SQUAD_SLOT_5"
	| "FACILITY_GUARD_POST"
	| "FACILITY_MARKET"
	| "FACILITY_TRAINING"
	| "FACILITY_GODS_BLESSING"

export type HeroInstance = {
	UUID: string,
	TemplateId: string,
	DisplayName: string,
	Archetype: HeroArchetype,
	Stars: number,
	Rarity: number?, -- Inherent rarity tier (Phase 4 §7); multiplies base stats, never changes
	Level: number,
	XP: number,
	QualityScalar: number,
	BaseHP: number,
	BaseATK: number,
	AttackRange: number,
	AttackInterval: number,
	BaseLabor: number,
	CurrentStamina: number,
	MaxStamina: number,
	ComaUntilTimestamp: number,
	IsHardAuditComa: boolean,
	Assignment: HeroAssignment,
	Locked: boolean,
	Favorite: boolean,
	OverflowXP: number,
	SynthesisHistory: any,
	EquippedArtifactUUID: string?,
}

export type ArtifactInstance = {
	UUID: string,
	TemplateId: string,
	DisplayName: string,
	Type: ArtifactCatalog.WeaponType,
	Star: number, -- 1..7
	Rarity: number, -- 1..16
	Level: number?, -- Legacy save field; ignored by combat and promotion.
	EquippedHeroUUID: string?,
	Locked: boolean,
}

export type FacilityData = {
	Level: number,
	AssignedHeroUUIDs: { string },
}

export type PlayerProfile = {
	SchemaVersion: number,
	UnlockedResearch: { [string]: boolean }?, -- Legacy Pit compatibility only; no research UI or unlocks.
	PitMaterials: { [string]: number },
	PitRevision: number,
	PlotIndex: number,
	Raid: { LastRewardedRaid: number, BestDamage: number, Kills: number, Participations: number }?,
	PurchaseIds: { string }?, -- Robux receipts already granted, newest last (ShopService)
	LastSeenUpdateId: string?, -- the last update alert shown (AnnouncementService, schema v17)
	Currencies: {
		Gold: number,
		Gems: number,
	},
	BossPity: number?,
	ArtifactBannerPity: number?,
	ArtifactBanner10Pity: number?,
	HeroBannerPity: number?,
	HeroPermanentPity: number?,
	HeroLimitedPity: number?,
	HeroLimitedFeaturedGuarantee: boolean?, -- 50/50 lost: the next A Star's Arrival pity is the featured hero
	RiftLuresOwned: number?,
	Heroes: { [string]: HeroInstance },
	DeployedSquadOrder: { string },
	Artifacts: { [string]: ArtifactInstance },
	Facilities: {
		GuardPost: FacilityData,
		Market: FacilityData,
		TrainingGrounds: FacilityData,
		GodsBlessing: FacilityData,
	},
	FortressTree: FortressTree.Tree,
	Onboarding: Onboarding.State,
	Unlocks: { [string]: boolean },
	HighestClearedBiomeBoss: number?,
	HighestClearedFloor: number?,
	MaxFloorReached: number?,
	LastLogoutTimestamp: number?,
	LastActiveTimestamp: number?,
	Rewards: RewardRules.State?, -- daily / weekly / playtime claims and redeemed codes (RewardsService)
	BattlePass: BattlePassRules.State?, -- season, XP, premium and claimed rewards (BattlePassService)
	Potions: { [string]: number }?, -- potions owned, by PotionConfig id (PotionService)
	Boosts: { [string]: number }?, -- seconds left on each running potion boost, by effect
	ForgeRoll: ForgeRollRules.State?, -- Open Forge rolled pedestal slots & Auto-Roll filter (schema v12)
}

--============================================================================
-- 2. PROFILE CREATION & HERO FACTORY
--============================================================================

local DataManager = {}
_G.DataManager = DataManager
print("[DataManager] _G.DataManager registered at line 145")
local ActiveProfiles: { [Player]: PlayerProfile } = {}

function DataManager.ApplySettingsAttributes(player: Player, s: SettingsConfig.SettingsState?)
	applySettingsAttributes(player, s)
end

SaveUserSettingsFunc.OnServerInvoke = function(player: Player, rawSettings: any): { Success: boolean, Settings: SettingsConfig.SettingsState? }
	local profile = ActiveProfiles[player]
	if not profile then
		return { Success = false }
	end

	local now = os.clock()
	if now - (lastSettingsSave[player] or 0) < 0.25 then
		return { Success = false }
	end
	lastSettingsSave[player] = now

	local clean = SettingsConfig.Sanitize(rawSettings)
	profile.Settings = clean
	applySettingsAttributes(player, clean)

	-- Debounce immediate DataStore checkpoints so slider drags/spammers cannot saturate UpdateAsync;
	-- autosave and PlayerRemoving always persist the latest settings.
	if now - (lastSettingsPersist[player] or -math.huge) >= SETTINGS_PERSIST_COOLDOWN then
		lastSettingsPersist[player] = now
		task.spawn(function()
			DataManager.SaveProfile(player)
		end)
	end

	return { Success = true, Settings = clean }
end

-- Support facilities start at level 0 (not built) until the Fortress Tree raises them.
local function createDefaultFacility(level: number?): FacilityData
	return ProfileMigrations.BlankFacility(level or 1)
end

function DataManager.EnsureFacilities(profile: any)
	if not profile.Facilities then
		profile.Facilities = {}
	end
	-- The Infirmary was removed (Phase 4); its heroes return to the bench in SyncProfile.
	profile.Facilities.Infirmary = nil
	if not profile.Facilities.GuardPost then
		profile.Facilities.GuardPost = createDefaultFacility()
	end
	if not profile.Facilities.Market then
		profile.Facilities.Market = createDefaultFacility(0)
	end
	if not profile.Facilities.TrainingGrounds then
		profile.Facilities.TrainingGrounds = createDefaultFacility(0)
	end
	if not profile.Facilities.GodsBlessing then
		profile.Facilities.GodsBlessing = createDefaultFacility(0)
	end
	if profile.HighestClearedBiomeBoss == nil then
		profile.HighestClearedBiomeBoss = 0
	end
	if profile.HighestClearedFloor == nil then
		profile.HighestClearedFloor = 0
	end
	if profile.MaxFloorReached == nil then
		profile.MaxFloorReached = math.max(1, (profile.HighestClearedFloor or 0) + 1)
	end
	if profile.LastActiveTimestamp == nil then
		profile.LastActiveTimestamp = os.time()
	end
	if profile.LastLogoutTimestamp == nil then
		profile.LastLogoutTimestamp = os.time()
	end
end

function DataManager.CreateArtifact(templateId: string, star: number?, rarity: number?): (string, ArtifactInstance)
	local seed = ArtifactCatalog.Seeds[templateId] or ArtifactCatalog.Seeds.art_hunters_shortbow or ArtifactCatalog.Seeds.art_iron_broadsword
	local uuid = "art_" .. string.gsub(HttpService:GenerateGUID(false), "-", ""):sub(1, 10)
	local artifact: ArtifactInstance = {
		UUID = uuid,
		TemplateId = seed.TemplateId,
		DisplayName = seed.DisplayName,
		Type = seed.Type,
		Star = star or 1,
		Rarity = seed.RarityTier or rarity or 1, -- rarity is inherent to the template
		EquippedHeroUUID = nil,
		Locked = false,
	}
	return uuid, artifact
end

-- One weapon type per archetype: re-derive saved artifact types from their
-- templates (legacy SWORD/SHIELD -> SWORD_SHIELD), drop removed templates such
-- as rings, and swap heroes off weapons their archetype can no longer hold.
function DataManager.MigrateArtifactTypes(profile: PlayerProfile)
	-- A hero's archetype is its template's (Miner became Berserker). Re-derive it before the
	-- equip check below, or a renamed archetype would be stripped of its own weapon. Its name is
	-- the template's too: heroes save their DisplayName when summoned, so a renamed hero (Rourke
	-- became Rook) would keep the old name on cards and nameplates. Players can't rename heroes.
	for _, hero in pairs(profile.Heroes) do
		local heroSeed = HeroCatalog.Seeds[hero.TemplateId]
		if heroSeed and hero.Archetype ~= heroSeed.Archetype then
			hero.Archetype = heroSeed.Archetype :: HeroArchetype
		end
		if heroSeed and hero.DisplayName ~= heroSeed.DisplayName then
			hero.DisplayName = heroSeed.DisplayName
		end
	end

	for uuid, artifact in pairs(profile.Artifacts) do
		local seed = ArtifactCatalog.Seeds[artifact.TemplateId]
		if seed then
			artifact.Type = seed.Type
			artifact.DisplayName = seed.DisplayName
		else
			local owner = artifact.EquippedHeroUUID and profile.Heroes[artifact.EquippedHeroUUID]
			if owner and owner.EquippedArtifactUUID == uuid then
				owner.EquippedArtifactUUID = nil
			end
			profile.Artifacts[uuid] = nil
		end
	end

	for heroUUID, hero in pairs(profile.Heroes) do
		local equipped = hero.EquippedArtifactUUID and profile.Artifacts[hero.EquippedArtifactUUID]
		if hero.EquippedArtifactUUID and not equipped then
			hero.EquippedArtifactUUID = nil
		elseif equipped and not ArtifactCatalog.CanHeroEquip(hero.Archetype, equipped.Type) then
			equipped.EquippedHeroUUID = nil
			hero.EquippedArtifactUUID = nil
			for uuid, candidate in pairs(profile.Artifacts) do
				if not candidate.EquippedHeroUUID and ArtifactCatalog.CanHeroEquip(hero.Archetype, candidate.Type) then
					candidate.EquippedHeroUUID = heroUUID
					hero.EquippedArtifactUUID = uuid
					break
				end
			end
		end
	end
end

function DataManager.CreateHeroFromSeed(seedId: string, forceQuality: number?): (string, HeroInstance)
	local seed = HeroCatalog.Seeds[seedId] or HeroCatalog.Seeds.hero_han
	local uuid = "h_" .. string.gsub(HttpService:GenerateGUID(false), "-", ""):sub(1, 10)
	local q = forceQuality or (math.round((0.90 + math.random() * 0.25) * 100) / 100)

	local hero: HeroInstance = {
		UUID = uuid,
		TemplateId = seed.HeroId,
		DisplayName = seed.DisplayName,
		Archetype = seed.Archetype :: HeroArchetype,
		Stars = seed.BaseStar, -- every hero is summoned at 1★
		Rarity = HeroCatalog.RarityOf(seed.HeroId),
		Level = 1,
		XP = 0,
		QualityScalar = q,
		BaseHP = seed.NativeHP,
		BaseATK = seed.NativeATK,
		AttackRange = seed.AttackRange,
		AttackInterval = seed.AttackInterval,
		BaseLabor = seed.NativeLabor,
		CurrentStamina = 100.0,
		MaxStamina = 100.0,
		ComaUntilTimestamp = 0,
		IsHardAuditComa = false,
		Assignment = "BENCHED",
		Locked = false,
		Favorite = false,
		OverflowXP = 0,
		SynthesisHistory = { DonorsConsumed = 0, XPGained = 0, Promotions = 0 },
	}
	return uuid, hero
end

local function createDefaultPlayerProfile(): PlayerProfile
	-- Gide leads the starting squad (replacing Jenna; Han was the starter before he became Mythical).
	local gideUUID, gideHero = DataManager.CreateHeroFromSeed("hero_gide", 1.05)
	gideHero.Assignment = "SQUAD_SLOT_1"
	gideHero.Locked = true

	local catioUUID, catioHero = DataManager.CreateHeroFromSeed("hero_catio", 1.02)
	catioHero.Assignment = "BENCHED"

	-- One 1★ starter weapon for each starting hero. New profiles used to get seven more (forge and fodder test
	-- weapons); economy Step 4 removed them, and saved profiles keep theirs. The Forge pedestals sell the next one.
	local axeUUID, axeArt = DataManager.CreateArtifact("art_miner_pickaxe", 1, 1)
	local f4_UUID, f4_Art = DataManager.CreateArtifact("art_miner_pickaxe", 1, 1)

	gideHero.EquippedArtifactUUID = axeUUID
	axeArt.EquippedHeroUUID = gideUUID

	catioHero.EquippedArtifactUUID = f4_UUID
	f4_Art.EquippedHeroUUID = catioUUID

	-- Only a brand-new profile starts the first-session funnel clock (OnboardingFunnel).
	local onboarding = Onboarding.NewState()
	onboarding.FirstJoinAt = os.time()

	return {
		SchemaVersion = ProfileMigrations.CurrentSchema,
		PitMaterials = {
			PromotionStone = 2,
		},
		PitRevision = 0,
		PlotIndex = 1,
		Raid = { LastRewardedRaid = 0, BestDamage = 0, Kills = 0, Participations = 0 },
		Currencies = {
			Gold = 500,
			Gems = TowerHardcore.StarterGems, -- Phase 6: one 10-pull with its guaranteed Rare (testers use DEV_GRANT_RESOURCES)
		},

		ArtifactBannerPity = 0,
		ArtifactBanner10Pity = 0,
		HeroBannerPity = 0,
		HeroPermanentPity = 0, -- Call of the Rift: Exalted+ hero guaranteed at HeroCatalog.PermanentBanner.MaxPity
		HeroLimitedPity = 0, -- A Star's Arrival: Exalted+ hero guaranteed at HeroCatalog.LimitedBanner.MaxPity
		HeroLimitedFeaturedGuarantee = false, -- 50/50: set when an Exalted+ pull is not the featured hero

		Heroes = {
			[gideUUID] = gideHero,
			[catioUUID] = catioHero,
		},
		Artifacts = {
			[axeUUID] = axeArt,
			[f4_UUID] = f4_Art,
		},
		DeployedSquadOrder = { gideUUID },
		Facilities = {
			GuardPost = createDefaultFacility(1),
			Market = createDefaultFacility(0),
			TrainingGrounds = createDefaultFacility(0),
			GodsBlessing = createDefaultFacility(0),
		},
		FortressTree = FortressTree.DefaultTree(),
		Onboarding = onboarding,
		Unlocks = { Summon = true },
		HighestClearedBiomeBoss = 0,
		HighestClearedFloor = 0,
		MaxFloorReached = 1,
		LastLogoutTimestamp = os.time(),
		LastActiveTimestamp = os.time(),
		Rewards = RewardRules.NewState(),
		BattlePass = BattlePassRules.NewState(os.time()), -- schema v11
		Potions = {},
		Boosts = {},
		ForgeRoll = ForgeRollRules.NewState(), -- schema v12
		Notoriety = NotorietyRules.NewState(), -- thefts, bounties claimed, escapes (B6, schema v10)
		LastSeenUpdateId = "", -- the last update alert shown (GDD §4.8.1, schema v17)
	}
end

--============================================================================
-- 3. PUBLIC API & CLIENT SYNC
--============================================================================

function DataManager.GetProfile(player: Player): PlayerProfile?
	local profile = ActiveProfiles[player]
	if profile and (profile.SchemaVersion or 1) < 2 then PitService.EnsureDefaults(profile) end
	return profile
end

function DataManager.SendToast(player: Player, message: string, colorType: string?, receipt: TowerRun.RelicReceipt?)
	SystemToastEvent:FireClient(player, message, colorType or "INFO", receipt)
end

function DataManager.BroadcastToast(message: string, colorType: string?)
	SystemToastEvent:FireAllClients(message, colorType or "ALERT")
end

-- A server-wide headline (NewsService, B0): thefts, duel results, big pulls and the like.
-- `endsIn`: seconds until its countdown (a bounty) runs out.
function DataManager.PostNews(item: any, endsIn: number?)
	NewsService.Post(item, endsIn)
end

function DataManager.FirePremiumPackReveal(player: Player, payload: any)
	if player and player.Parent == Players then
		if type(payload) == "table" and payload.EventId == nil then
			payload.EventId = HttpService:GenerateGUID(false)
		end
		PremiumPackRevealEvent:FireClient(player, payload)
	end
end

function DataManager.PostBigPullNews(player: Player, summonedList: { HeroInstance })
	for _, hero in ipairs(summonedList) do
		if type(hero) == "table" and type(hero.Rarity) == "number" and hero.Rarity >= 6 then
			NewsService.Post({
				Kind = "BIG_PULL",
				ActorUserId = player.UserId,
				ActorName = player.DisplayName,
				ItemName = hero.DisplayName,
				Tier = hero.Rarity,
			})
		end
	end
end

-- Reputation (NotorietyService, B6): a theft, a bounty claimed or an escape by `player` against
-- `victimUserId`. Training, friends and the daily per-victim cap are filtered there.
function DataManager.RecordNotoriety(player: Player, kind: string, victimUserId: number, training: boolean?)
	if kind ~= "THEFT" and kind ~= "CLAIM" and kind ~= "ESCAPE" then return end
	NotorietyService.Record(player, kind :: any, victimUserId, training)
end

-- Build a sanitized copy of profile for client UI (hiding secret directive of rented mercenary!)
function DataManager.EnsureRaidData(profile: any): any
	local raid = profile.Raid
	if type(raid) ~= "table" then
		raid = {}
		profile.Raid = raid
	end
	for _, key in { "LastRewardedRaid", "BestDamage", "Kills", "Participations" } do
		if type(raid[key]) ~= "number" or raid[key] ~= raid[key] then raid[key] = 0 end
	end
	return raid
end

-- What each client last received. Every sync diffs the live profile against this copy and sends only
-- the difference (Shared/Util/ProfileDelta); the first sync, and any sync after ResyncProfile, sends
-- the whole profile. Nothing is sent when nothing changed.
local SentProfiles: { [Player]: any } = {}

local function sendProfile(player: Player, profile: any)
	local sent = SentProfiles[player]
	if not sent then
		SentProfiles[player] = ProfileDelta.DeepCopy(profile)
		ProfileDeltaSyncEvent:FireClient(player, profile)
		return
	end
	local delta = ProfileDelta.Diff(sent, profile)
	if delta then
		ProfileDelta.Apply(sent, ProfileDelta.DeepCopy(delta))
		ProfileDeltaSyncEvent:FireClient(player, delta)
	end
end

-- Makes the next sync send the whole profile again (a respawn does this, which also repairs any drift).
function DataManager.ResyncProfile(player: Player)
	SentProfiles[player] = nil
end

-- Takes no arguments: the client can only ask for its own profile, at most once per cooldown.
RequestProfileResyncEvent.OnServerEvent:Connect(function(player: Player)
	local now = os.clock()
	if now - (lastProfileResync[player] or -math.huge) < PROFILE_RESYNC_COOLDOWN then return end
	lastProfileResync[player] = now
	local profile = ActiveProfiles[player]
	if not profile then return end -- still loading: the first sync will send the whole profile
	SentProfiles[player] = nil
	sendProfile(player, profile)
end)

-- Sends what changed and nothing else: no migrations, no squad rebuild, no plot refresh. For frequent
-- changes that only move numbers the client displays (kill Gold and Gems, passive Gold, stamina).
-- Anything that changes the squad, equipment, facilities or hero stats must use SyncProfile.
function DataManager.SyncLight(player: Player)
	local profile = ActiveProfiles[player]
	if profile then
		sendProfile(player, profile)
	end
end

function DataManager.SyncProfile(player: Player, progressionOnly: boolean?)
	local profile = ActiveProfiles[player]
	if not profile then
		return
	end

	-- Artifacts dictionary migration for existing profiles
	if not profile.Artifacts then
		profile.Artifacts = {}
	end
	if next(profile.Artifacts) == nil then
		local bUUID, bArt = DataManager.CreateArtifact("art_hunters_shortbow", 1, 1)
		local sUUID, sArt = DataManager.CreateArtifact("art_rusty_daggers", 1, 1)
		local aUUID, aArt = DataManager.CreateArtifact("art_miner_pickaxe", 1, 1)
		profile.Artifacts[bUUID] = bArt
		profile.Artifacts[sUUID] = sArt
		profile.Artifacts[aUUID] = aArt

		for _, h in pairs(profile.Heroes) do
			if h.TemplateId == "hero_jenna" and not h.EquippedArtifactUUID then
				h.EquippedArtifactUUID = bUUID
				bArt.EquippedHeroUUID = h.UUID
			elseif h.TemplateId == "hero_han" and not h.EquippedArtifactUUID then
				h.EquippedArtifactUUID = sUUID
				sArt.EquippedHeroUUID = h.UUID
			elseif h.TemplateId == "hero_catio" and not h.EquippedArtifactUUID then
				h.EquippedArtifactUUID = aUUID
				aArt.EquippedHeroUUID = h.UUID
			end
		end
	end
	DataManager.MigrateArtifactTypes(profile)
	-- Raid bosses (docs/raid-boss-plan.md §10): idempotent payout key and raid stats. Lazy, so old profiles gain it.
	DataManager.EnsureRaidData(profile)
	-- The Gilded Mirror and Gilded Anvil Spark counters: lazy, so old profiles gain them.
	MirrorBanner.EnsureSpark(profile)
	AnvilBanner.EnsureSpark(profile)
	BannerFairness.EnsureWishlist(profile)
	AutoSynthRules.Sanitize(profile) -- economy Step 11: a marked auto-feed hero that is gone is cleared
	-- Crafting was removed with the Gold banner: drop its old materials from the Backpack.
	if profile.PitMaterials then
		for _, id in { "IronGear", "RiftOrb", "AegisGem", "StarDust", "VoidPowder" } do
			profile.PitMaterials[id] = nil
		end
	end
	-- Forge Gold banner migration: rarity is inherent to the template, every artifact has a Locked
	-- flag, and the banner counters exist and sit below their guarantees.
	for _, art in pairs(profile.Artifacts) do
		local seed = ArtifactCatalog.Seeds[art.TemplateId]
		if seed and art.Rarity ~= seed.RarityTier then
			art.Rarity = seed.RarityTier
		end
		if type(art.Locked) ~= "boolean" then
			art.Locked = false
		end
	end
	if type(profile.ArtifactBannerPity) ~= "number" then profile.ArtifactBannerPity = 0 end
	profile.ArtifactBannerPity = math.max(0, math.floor(profile.ArtifactBannerPity))
	if type(profile.ArtifactBanner10Pity) ~= "number" then profile.ArtifactBanner10Pity = 0 end
	profile.ArtifactBanner10Pity = math.clamp(math.floor(profile.ArtifactBanner10Pity), 0, 9)
	-- 50/50 rule (added with Exalted+ hero pity): older profiles have no flag yet.
	if type(profile.HeroLimitedFeaturedGuarantee) ~= "boolean" then profile.HeroLimitedFeaturedGuarantee = false end

	-- Auto-migrate legacy SQUAD assignments or DeployedSquadOrder into the open squad slots
	local openSlots = DataManager.MaxSquadSlots(profile)
	local occupiedSlots: { [number]: string } = {}
	for uuid, h in pairs(profile.Heroes) do
		-- Migration: coma recovery once cleared this field to nil; the schema default is 0.
		if type(h.ComaUntilTimestamp) ~= "number" then
			h.ComaUntilTimestamp = 0
		end
		local slotNum = tonumber(string.match(h.Assignment or "", "^SQUAD_SLOT_(%d+)"))
		if slotNum and slotNum >= 1 and slotNum <= 5 then
			occupiedSlots[slotNum] = uuid
		end
	end
	-- One-time migration for saves from before squad slots. It must not run again: the order still
	-- lists a hero the player just benched, and re-deploying it made REMOVE look broken.
	local legacyOrder = not (profile :: any).SquadSlotsMigrated and next(occupiedSlots) == nil
	;(profile :: any).SquadSlotsMigrated = true
	if legacyOrder and profile.DeployedSquadOrder then
		for _, uuid in ipairs(profile.DeployedSquadOrder) do
			local h = profile.Heroes[uuid]
			if h and not string.find(h.Assignment or "", "^SQUAD_SLOT_") and not string.find(h.Assignment or "", "^FACILITY_") then
				for s = 1, openSlots do
					if not occupiedSlots[s] then
						h.Assignment = ("SQUAD_SLOT_" .. tostring(s)) :: HeroAssignment
						occupiedSlots[s] = uuid
						break
					end
				end
			end
		end
	end
	for uuid, h in pairs(profile.Heroes) do
		if h.Assignment == ("SQUAD" :: any) then
			for s = 1, openSlots do
				if not occupiedSlots[s] then
					h.Assignment = ("SQUAD_SLOT_" .. tostring(s)) :: HeroAssignment
					occupiedSlots[s] = uuid
					break
				end
			end
			if not string.find(h.Assignment or "", "^SQUAD_SLOT_") then
				h.Assignment = "BENCHED"
			end
		elseif not h.Assignment or h.Assignment == ("" :: any) or h.Assignment == ("FACILITY_INFIRMARY" :: any) then
			-- Unknown, empty or removed (Infirmary) assignments return to the bench.
			h.Assignment = "BENCHED"
		end
	end

	-- Heroes standing in a squad slot that is no longer open go back to the bench.
	for _, h in pairs(profile.Heroes) do
		local slotNum = tonumber(string.match(h.Assignment or "", "^SQUAD_SLOT_(%d+)$"))
		if slotNum and slotNum > openSlots then
			h.Assignment = "BENCHED"
		end
	end

	-- Reconcile DeployedSquadOrder from Hero Assignments
	local deployed: { string } = {}
	for slot = 1, 5 do
		local slotTag = "SQUAD_SLOT_" .. tostring(slot)
		for uuid, h in pairs(profile.Heroes) do
			if h.Assignment == slotTag then
				table.insert(deployed, uuid)
				break
			end
		end
	end
	profile.DeployedSquadOrder = deployed

	-- Notify CombatSimulation and PlotManager if loaded
	if not progressionOnly and _G.CombatSimulation and _G.CombatSimulation.RebuildPlayerSquad then
		_G.CombatSimulation.RebuildPlayerSquad(player)
	end
	if _G.PlotManager and _G.PlotManager.RefreshPlotVisuals then
		_G.PlotManager.RefreshPlotVisuals(player)
	end

	-- Mirror heroes copy the best normal hero (docs/gilded-mirror-plan.md): derived, so recomputed on every sync.
	StatFormulas.RefreshMirrorSources(profile)
	if progressionOnly and _G.CombatSimulation and _G.CombatSimulation.RefreshPlayerHeroStats then
		_G.CombatSimulation.RefreshPlayerHeroStats(player)
	end
	DataManager.UpdateSquadPower(player)
	-- Derived (never saved): the summon screen discloses the first ten-pull guarantee.
	;(profile :: any).FirstTenPullShowcase = OnboardingService.ShowcaseFirstPull(profile)
	DataManager.ApplySettingsAttributes(player, profile.Settings)
	forgeTransactions.Snapshot(profile)
	sendProfile(player, profile)
	OnboardingService.Push(player)
end

-- Squad Power and the player list (Phase 5 §2.3-2.4). The server computes Squad Power so the HUD
-- badge and every player's list column agree; leaderstats writes are throttled to one per 2 s.
local lastLeaderstatsWrite: { [Player]: number } = {}
local function ensureLeaderstats(player: Player): (IntValue, NumberValue)
	local folder = player:FindFirstChild("leaderstats")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "leaderstats"
		folder.Parent = player
	end
	local floor = folder:FindFirstChild("Floor") :: IntValue?
	if not floor then
		floor = Instance.new("IntValue")
		floor.Name = "Floor" -- first stat: Roblox sorts the player list by it
		floor.Parent = folder
	end
	local power = folder:FindFirstChild("Power") :: NumberValue?
	if not power then
		power = Instance.new("NumberValue")
		power.Name = "Power"
		power.Parent = folder
	end
	return floor :: IntValue, power :: NumberValue
end

function DataManager.UpdateSquadPower(player: Player)
	local profile = ActiveProfiles[player]
	if not profile then return end
	local total, perHero = StatFormulas.GetSquadPower(profile, DataManager.GetTrainingMultiplier(player))
	;(profile :: any).SquadPower = total
	;(profile :: any).SquadPowerByHero = perHero
	local floorStat, powerStat = ensureLeaderstats(player)
	local curFloorAttr = player.Character and player.Character:GetAttribute("TowerFloorId")
	floorStat.Value = if typeof(curFloorAttr) == "number" and curFloorAttr > 0 then curFloorAttr else (profile.HighestClearedFloor or 0)
	local now = os.clock()
	if powerStat.Value ~= total and now - (lastLeaderstatsWrite[player] or -99) >= 2 then
		lastLeaderstatsWrite[player] = now
		powerStat.Value = total
	elseif powerStat.Value ~= total then
		-- Catch up after the throttle window so the list never stays stale.
		task.delay(2, function()
			if player.Parent and ActiveProfiles[player] then
				lastLeaderstatsWrite[player] = os.clock()
				powerStat.Value = (ActiveProfiles[player] :: any).SquadPower or powerStat.Value
			end
		end)
	end

	local sss = game:GetService("ServerScriptService")
	local powerSys = sss:FindFirstChild("PowerLeaderboardSystem")
	local powerDS = powerSys and powerSys:FindFirstChild("PowerDataStore")
	if powerDS then
		local ok, mod = pcall(require, powerDS)
		if ok and mod and (mod :: any).RecordPower then
			(mod :: any).RecordPower(player.UserId, total)
		end
	end
end

-- Pit operations and participation EXP skip SyncProfile's migrations and squad rebuild. `changed` and
-- `removed` say which heroes the caller touched; what travels is whatever the diff finds.
function DataManager.SyncPitDelta(player: Player, changed: any, removed: any)
	local profile = ActiveProfiles[player]
	if not profile then return end
	-- A promoted or levelled normal hero can change what every mirror hero copies: send those heroes too.
	if StatFormulas.RefreshMirrorSources(profile) then
		for uuid, hero in pairs(profile.Heroes) do
			if StatFormulas.IsMirror(hero) then changed[uuid] = hero end
		end
	end
	if _G.CombatSimulation and _G.CombatSimulation.RefreshPlayerHeroStats then
		_G.CombatSimulation.RefreshPlayerHeroStats(player)
	end
	local facilityChanged = false
	for _, hero in pairs(changed) do
		if string.find(hero.Assignment or "", "^FACILITY_") then facilityChanged = true break end
	end
	if facilityChanged and _G.PlotManager and _G.PlotManager.RefreshPlotVisuals then
		_G.PlotManager.RefreshPlotVisuals(player)
	end
	DataManager.UpdateSquadPower(player)
	forgeTransactions.Snapshot(profile) -- stamps profile.ForgeRevision
	sendProfile(player, profile)
end

function DataManager.AdjustHonor(_player: Player, _delta: number, _markBetrayalRogue: boolean?)
end

-- One slot to start; the Fortress Tree's Command branch opens the other four (Phase 4).
function DataManager.MaxSquadSlots(profile: PlayerProfile): number
	return FortressTree.SquadSlots(profile and profile.FortressTree)
end

--============================================================================
-- 4. GACHA SUMMONING, THE PIT SYNTHESIS & STAR PROMOTION
--============================================================================

local function isLimitedBanner(bannerId: string?): boolean
	return bannerId == "banner_a_stars_arrival" or bannerId == "A_STARS_ARRIVAL" or bannerId == "LIMITED"
end

-- Summon luck from God's Blessing (Phase 4 §6.3), read when the pull is made.
function DataManager.GetSummonLuck(player: Player): number
	local profile = ActiveProfiles[player]
	local blessing = profile and profile.Facilities and profile.Facilities.GodsBlessing
	if not profile then return 0 end
	-- A Luck Potion (GDD §4.9) works with or without the fountain, and adds on top of its cap.
	if not blessing or blessing.Level <= 0 then return PotionRules.Bonus(profile, "Luck") end
	local sumLabor = 0
	local now = os.time()
	for _, uuid in ipairs(blessing.AssignedHeroUUIDs) do
		local hero = profile.Heroes[uuid]
		if hero and (hero.ComaUntilTimestamp or 0) <= now then
			sumLabor += StatFormulas.GetEffectiveLabor(hero, "FACILITY_GODS_BLESSING")
		end
	end
	local perks = FortressTree.PerkBonuses(profile.FortressTree)
	return SummonLuck.Luck(blessing.Level, sumLabor, perks.BlessingLuck) + PotionRules.Bonus(profile, "Luck")
end

-- Rolls one rarity tier on a hero banner with the luck-boosted rates (FairRates and the soft-pity ramp while
-- BannerSoftPity is on). `minTier` forces the 10-pull or hard-pity floor; `pull` is the pity count including this
-- pull. Returns the tier and the rates it was rolled from.
local function rollBannerTier(banner: any, luck: number, minTier: number?, pull: number): (number, { number })
	local rates = SummonLuck.ApplyLuck(BannerFairness.Rates(banner), luck)
	rates = BannerFairness.SoftPityRates(rates, banner, pull)
	local tier = if minTier then SummonLuck.RollAtLeast(rates, minTier, math.random()) else SummonLuck.Roll(rates, math.random())
	return tier, rates
end

-- A new hero of `tier` from the banner: an even pick from the tier's pool, else its single hero.
local function bannerHeroForTier(banner: any, tier: number): (string, HeroInstance)
	local bannerPool = banner.HeroesPoolByStar and banner.HeroesPoolByStar[tier]
	local chosenId = if bannerPool and #bannerPool > 0 then bannerPool[math.random(1, #bannerPool)] else banner.HeroesByStar[tier]
	if not chosenId then
		local pool = HeroCatalog.PoolByStar[tier] or HeroCatalog.PoolByStar[1]
		chosenId = pool[math.random(1, #pool)]
	end
	return DataManager.CreateHeroFromSeed(chosenId)
end

local function validateCallerPlotOwnership(player: Player, targetPlot: any?): boolean
	if _G.PlotManager and _G.PlotManager.IsPlayerPlotOwner then
		return _G.PlotManager.IsPlayerPlotOwner(player, targetPlot)
	end
	return true
end

-- The Gilded Mirror (Robux only, granted by ShopService): no luck and no pity; the ten-pull floor and the
-- Spark come from MirrorBanner. Returns the same shape as RollSummons.
function DataManager.RollMirrorSummons(player: Player, count: number): ({ HeroInstance }, number, number, any, string, boolean)
	local profile = ActiveProfiles[player] :: PlayerProfile
	local spark = MirrorBanner.EnsureSpark(profile)
	local summonedList: { HeroInstance } = {}
	local bestTier = 0
	for _, tier in MirrorBanner.RollTiers(count, function() return math.random() end) do
		local uuid, hero = DataManager.CreateHeroFromSeed(MirrorBanner.HeroForTier(tier))
		profile.Heroes[uuid] = hero
		table.insert(summonedList, hero)
		bestTier = math.max(bestTier, tier)
	end
	if MirrorBanner.AddPulls(spark, count) > 0 then
		DataManager.SendToast(player, "Spark ready|Choose any Gilded Mirror hero in the Store", "SUCCESS")
	end
	DataManager.PostBigPullNews(player, summonedList)
	return summonedList, bestTier, 0, HeroCatalog.MirrorBanner, "MirrorSpark", false
end

-- The Gilded Anvil (Robux only, granted by ShopService): no luck and no pity; custom Focus (40% / 12%),
-- 10-pull Focus guarantee, and 60-pull Spark come from AnvilBanner. Paid Robux receipts pass
-- allowOverCap = true so a paying customer never stalls with an ungranted receipt when full.
function DataManager.RollAnvilSummons(player: Player, count: number, allowOverCap: boolean?): ({ ArtifactInstance }, boolean, string?)
	local profile = ActiveProfiles[player] :: PlayerProfile
	if not profile then
		return {}, false, "Profile not loaded"
	end
	if not profile.Artifacts then
		profile.Artifacts = {}
	end
	local safeCount = if count == 10 then 10 else 1
	local cap = InventoryCapacity.ArtifactCap(profile.FortressTree)
	if not allowOverCap and InventoryCapacity.ArtifactCount(profile) + safeCount > cap then
		DataManager.SendToast(player, string.format("Artifacts full|%d max · Promote or free space", cap), "WARN")
		return {}, false, "Artifact inventory full"
	end

	local spark = AnvilBanner.EnsureSpark(profile)
	local summonedList: { ArtifactInstance } = {}
	local rolledIds = AnvilBanner.Roll(safeCount, spark.Focus, function() return math.random() end)
	for _, weaponId in ipairs(rolledIds) do
		local uuid, artifact = DataManager.CreateArtifact(weaponId, 1, 8)
		profile.Artifacts[uuid] = artifact
		table.insert(summonedList, artifact)
	end
	if AnvilBanner.AddPulls(spark, safeCount) > 0 then
		DataManager.SendToast(player, "Spark ready|Choose any Gildforged weapon in the Store", "SUCCESS")
	end
	return summonedList, true, nil
end

-- Economy Step 11 (AutoSynthFodder, player key): whether new Common/Uncommon heroes past the hero cap feed the hero the
-- Master marked in The Pit instead of the summon being refused.
function DataManager.AutoSynthActive(player: Player, profile: any): boolean
	return EconomyTuning:Get("AutoSynthFodder", player) == true and AutoSynthRules.TargetProblem(profile, profile.AutoSynthTarget) == nil
end

-- After a summon: while the roster is over the hero cap, this summon's Common and Uncommon heroes (weakest first) leave
-- the roster and feed the marked hero for free. They stay in `summoned` so the reveal still shows them.
function DataManager.AutoFeedOverflow(player: Player, profile: any, summoned: { HeroInstance })
	if not DataManager.AutoSynthActive(player, profile) then return end
	local over = InventoryCapacity.HeroCount(profile) - InventoryCapacity.HeroCap(profile.FortressTree)
	if over <= 0 then return end
	local donors = AutoSynthRules.PickFodder(summoned, over)
	if #donors == 0 then return end
	for _, hero in donors do
		local fed: any = hero
		profile.Heroes[fed.UUID] = nil
		fed.AutoFed = true -- the reveal can mark it
	end
	local applied, after = DataManager.PitService:AutoFeed(player, profile.AutoSynthTarget, donors)
	if not after then
		-- The Pit was busy or the mark went stale between the check and here: keep the heroes.
		for _, hero in donors do
			local kept: any = hero
			profile.Heroes[kept.UUID] = kept
			kept.AutoFed = nil
		end
		return
	end
	DataManager.SendToast(player, string.format("Auto-feed|%d spare hero%s fed to %s · +%s EXP", #donors, if #donors == 1 then "" else "es",
		after.DisplayName or "your hero", StatBalance.Format(applied)), "SUCCESS")
end

-- Rolls `count` heroes on a banner (no cost): pity, the 10-pull floor and God's Blessing luck all
-- apply. Used by Gem summons and by Robux summon packs (ShopService).
function DataManager.RollSummons(player: Player, bannerId: string, count: number): ({ HeroInstance }, number, number, any, string, boolean)
	if MirrorBanner.IsBanner(bannerId) then
		return DataManager.RollMirrorSummons(player, count)
	end
	local profile = ActiveProfiles[player] :: PlayerProfile
	local isLimited = isLimitedBanner(bannerId)
	local banner = if isLimited then HeroCatalog.LimitedBanner else HeroCatalog.PermanentBanner
	local bannerKey = isLimited and "HeroLimitedPity" or "HeroPermanentPity"
	local pityTier = banner.PityMinTier or 5
	local featuredId = banner.FeaturedHeroId or banner.HeroesByStar[banner.MaxStar]
	-- Economy Step 10: with BannerSoftPity on, every Exalted+ hit on A Star's Arrival is a 50/50 for the featured hero.
	local fair5050 = isLimited and BannerFairness.Featured5050(banner)

	if profile.HeroPermanentPity == nil then profile.HeroPermanentPity = profile.HeroBannerPity or 0 end
	if profile.HeroLimitedPity == nil then profile.HeroLimitedPity = 0 end

	local summonedList: { HeroInstance } = {}
	local luck = DataManager.GetSummonLuck(player)
	local bestTier = 0
	-- A new Master's first Call of the Rift ten-pull: Superior or better instead of Rare (GDD §4.7).
	local tenPullFloor = banner.TenPullMinTier
	if count == 10 and not isLimited and banner.FirstTenPullMinTier and OnboardingService.ShowcaseFirstPull(profile) then
		tenPullFloor = math.max(tenPullFloor, banner.FirstTenPullMinTier)
	end

	for pull = 1, count do
		local currentPity = (profile[bannerKey] or 0) + 1
		profile[bannerKey] = currentPity

		local uuid: string
		local hero: HeroInstance
		local tier: number

		if currentPity >= banner.MaxPity and isLimited and profile.HeroLimitedFeaturedGuarantee then
			-- 50/50 lost last time: this pity pull is the featured hero.
			uuid, hero = DataManager.CreateHeroFromSeed(featuredId)
			tier = banner.MaxStar
		else
			-- Hard pity: an Exalted or better hero, split by the luck-boosted rates of those tiers. Otherwise the 10th
			-- pull of a 10x is forced to Rare or better if the first nine were not.
			local floorTier = if currentPity >= banner.MaxPity then pityTier
				elseif count == 10 and pull == count and bestTier < tenPullFloor then tenPullFloor
				else nil
			local rates: { number }
			tier, rates = rollBannerTier(banner, luck, floorTier, currentPity)
			if fair5050 and tier >= pityTier then
				tier = BannerFairness.ResolveExalted(banner, rates, profile.HeroLimitedFeaturedGuarantee == true, math.random(), math.random())
			end
			uuid, hero = bannerHeroForTier(banner, tier)
		end
		if tier >= pityTier then
			profile[bannerKey] = 0 -- any Exalted+ hero, natural or pity, resets the counter
			if isLimited then
				-- 50/50: an Exalted+ hero that is not the featured one guarantees the featured hero at the next pity.
				profile.HeroLimitedFeaturedGuarantee = hero.TemplateId ~= featuredId
			end
		end
		bestTier = math.max(bestTier, tier)

		profile.Heroes[uuid] = hero
		table.insert(summonedList, hero)
	end

	-- Mirror permanent pity to legacy HeroBannerPity for backwards compatibility
	profile.HeroBannerPity = profile.HeroPermanentPity
	-- Wishlist Spark (economy Step 10): every Call of the Rift pull, Gems or Robux, counts towards a free pick.
	if not isLimited then
		local earned = BannerFairness.AddWishlistPulls(BannerFairness.EnsureWishlist(profile), count, BannerFairness.SparkPulls())
		if earned > 0 then
			DataManager.SendToast(player, "Wishlist Spark ready|Claim your wishlist hero at the Summoning Altar", "SUCCESS")
		end
	end
	DataManager.AutoFeedOverflow(player, profile, summonedList)
	return summonedList, bestTier, luck, banner, bannerKey, isLimited
end

RequestSummonFunc.OnServerInvoke = function(player: Player, arg1: any, arg2: any, arg3: any)
	-- Support flexible calling signatures:
	-- (player, pullCount, targetPlot, bannerId) or (player, bannerId, pullCount, targetPlot)
	local bannerId = "CALL_OF_THE_RIFT"
	local pullCount = 1
	local targetPlot: any? = nil

	if type(arg1) == "string" and (arg1 == "CALL_OF_THE_RIFT" or arg1 == "A_STARS_ARRIVAL" or arg1:match("^banner_")) then
		bannerId = arg1
		pullCount = tonumber(arg2) or 1
		targetPlot = arg3
	else
		pullCount = tonumber(arg1) or 1
		targetPlot = arg2
		if type(arg3) == "string" then
			bannerId = arg3
		end
	end

	if not validateCallerPlotOwnership(player, targetPlot) then
		return { Success = false, Message = "Plot ownership validation failed" }
	end
	local nowSummon = os.clock()
	if nowSummon - (lastSummonRequest[player] or -math.huge) < 0.4 then
		return { Success = false, Message = "Slow down." }
	end
	lastSummonRequest[player] = nowSummon
	-- Roblox Paid Random Items Policy: Gems are purchasable for Robux, so accounts with
	-- ArePaidRandomItemsRestricted cannot spend them on randomized gacha banners.
	if isPaidRandomRestricted(player) then
		DataManager.SendToast(player, "Summons unavailable|Paid random items are restricted for your account", "WARN")
		return { Success = false, Message = "Random summons are restricted for your account." }
	end
	if player.Parent ~= Players then
		return { Success = false, Message = "Player left" }
	end
	local profile = ActiveProfiles[player]
	if not profile then
		return { Success = false, Message = "Profile not loaded" }
	end
	-- The Gilded Mirror is Robux only (ShopService); it has no Gem price.
	if MirrorBanner.IsBanner(bannerId) then
		return { Success = false, Message = "The Gilded Mirror is summoned from the Store." }
	end

	local count = (pullCount == 10) and 10 or 1
	-- Heroes working in a facility are out of the backpack and don't count (InventoryCapacity).
	local heroCap = InventoryCapacity.HeroCap(profile.FortressTree)
	local heroCount = InventoryCapacity.HeroCount(profile)
	-- With auto-feed (economy Step 11) the summon goes ahead: spare Commons and Uncommons feed the marked hero.
	if heroCount + count > heroCap
		and not (DataManager.AutoSynthActive(player, profile) and AutoSynthRules.AllowsOverCap(heroCount, heroCap)) then
		local hint = if EconomyTuning:Get("AutoSynthFodder", player) == true then " · Mark an auto-feed hero in The Pit" else ""
		DataManager.SendToast(player, string.format("Heroes full|%d max · Synthesize some%s", heroCap, hint), "WARN")
		return { Success = false, Message = "Hero inventory full" }
	end

	local costBanner = if isLimitedBanner(bannerId) then HeroCatalog.LimitedBanner else HeroCatalog.PermanentBanner
	local gemCost = if count == 10 then costBanner.Cost10X else costBanner.Cost1X

	if profile.Currencies.Gems < gemCost then
		DataManager.SendToast(player, string.format("Not enough Gems|Need %d", gemCost), "WARN")
		return { Success = false, Message = "Insufficient Gems" }
	end
	-- While the first ten-pull carries its Superior guarantee, any other pull would spend it.
	if OnboardingService.ShowcaseFirstPull(profile) and (count ~= 10 or isLimitedBanner(bannerId))
		and profile.Currencies.Gems >= HeroCatalog.PermanentBanner.Cost10X then
		DataManager.SendToast(player, "Ten-pull first|Call of the Rift 10x · Superior+ guaranteed", "INFO")
		return { Success = false, Message = "First ten-pull first" }
	end

	profile.Currencies.Gems -= gemCost
	local summonedList, bestTier, luck, banner, bannerKey, isLimited = DataManager.RollSummons(player, bannerId, count)

	local pityRemaining = math.max(1, banner.MaxPity - (profile[bannerKey] or 0))
	BattlePassService.Progress(player, "Heroes", #summonedList) -- quests (GDD §4.9)
	DataManager.SyncProfile(player)
	OnboardingService.Report(player, "HeroSummoned")
	if isLimited then OnboardingService.Report(player, "LimitedSummoned") end
	-- A Legendary or Mythical hero is server news (B3); a ten-pull's legends merge into one headline.
	for _, hero in summonedList do
		if (hero.Rarity or 1) >= 6 then
			NewsService.Post({ Kind = "BIG_PULL", ActorUserId = player.UserId, ActorName = player.DisplayName,
				ItemName = hero.DisplayName, Tier = hero.Rarity })
		end
	end
	if luck > 0 and bestTier >= 3 and _G.PlotManager and _G.PlotManager.PulseBlessing then
		_G.PlotManager.PulseBlessing(player)
	end

	-- No success toast: the client plays a per-pull reveal, and a toast would spoil it.
	return {
		Success = true,
		Summoned = summonedList,
		BannerId = isLimited and "A_STARS_ARRIVAL" or "CALL_OF_THE_RIFT",
		PityRemaining = pityRemaining,
		PermanentPityRemaining = math.max(1, HeroCatalog.PermanentBanner.MaxPity - profile.HeroPermanentPity),
		LimitedPityRemaining = math.max(1, HeroCatalog.LimitedBanner.MaxPity - profile.HeroLimitedPity),
		SummonLuck = luck,
	}
end

-- Spends one banked Spark pick on a mirror hero the player chose.
local lastSparkClaim: { [Player]: number } = {}
Players.PlayerRemoving:Connect(function(player) lastSparkClaim[player] = nil end)
ClaimMirrorSparkFunc.OnServerInvoke = function(player: Player, heroId: any)
	local now = os.clock()
	if now - (lastSparkClaim[player] or -99) < 1 then
		return { Success = false, Message = "Slow down." }
	end
	lastSparkClaim[player] = now
	local profile = ActiveProfiles[player]
	if not profile then return { Success = false, Message = "Profile not loaded" } end
	if not MirrorBanner.IsSparkChoice(heroId) then return { Success = false, Message = "Choose a Gilded Mirror hero." } end
	local spark = MirrorBanner.EnsureSpark(profile)
	if spark.Selections <= 0 then
		return { Success = false, Message = string.format("Spark needs %d more pulls.", HeroCatalog.MirrorBanner.SparkPulls - spark.Pulls) }
	end
	local heroCap = InventoryCapacity.HeroCap(profile.FortressTree)
	if InventoryCapacity.HeroCount(profile) + 1 > heroCap then
		DataManager.SendToast(player, string.format("Heroes full|%d max · Synthesize some", heroCap), "WARN")
		return { Success = false, Message = "Hero inventory full" }
	end
	spark.Selections -= 1
	local ownedBefore = SummonCutsceneRules.CollectOwnedTemplates(profile.Heroes)
	local uuid, hero = DataManager.CreateHeroFromSeed(heroId :: string)
	profile.Heroes[uuid] = hero
	local newUUIDs = SummonCutsceneRules.StampNewMap(ownedBefore, { hero })
	DataManager.PostBigPullNews(player, { hero })
	DataManager.SendToast(player, string.format("Spark|%s joins your roster", hero.DisplayName), "SUCCESS")
	DataManager.SyncProfile(player)
	DataManager.FirePremiumPackReveal(player, {
		PackKind = "MIRROR_SPARK",
		BannerId = "GILDED_MIRROR",
		Label = hero.DisplayName,
		Items = { hero },
		NewUUIDs = newUUIDs,
	})
	return { Success = true, Hero = hero }
end

-- Call of the Rift's Wishlist Spark (economy Step 10, GDD §4.1). ("SET", heroId) saves the wishlist hero; ("CLAIM")
-- spends one banked pick on it. Banked picks stay claimable if the WishlistSpark key is later turned off.
local lastWishlistRequest: { [Player]: number } = {}
Players.PlayerRemoving:Connect(function(player) lastWishlistRequest[player] = nil end)
WishlistSparkFunc.OnServerInvoke = function(player: Player, action: any, heroId: any)
	local now = os.clock()
	if now - (lastWishlistRequest[player] or -99) < 0.5 then
		return { Success = false, Message = "Slow down." }
	end
	lastWishlistRequest[player] = now
	local profile = ActiveProfiles[player]
	if not profile then return { Success = false, Message = "Profile not loaded" } end
	local state = BannerFairness.EnsureWishlist(profile)
	if action == "SET" then
		if not BannerFairness.IsWishlistChoice(heroId) then
			return { Success = false, Message = "Choose a Call of the Rift Legendary or Mythical hero." }
		end
		state.Choice = heroId :: string
		DataManager.SyncProfile(player)
		local seed = HeroCatalog.Seeds[state.Choice]
		return { Success = true, Message = "Wishlist: " .. (if seed then seed.DisplayName else state.Choice) }
	elseif action == "CLAIM" then
		if state.Selections <= 0 then
			local sparkPulls = BannerFairness.SparkPulls()
			return { Success = false, Message = if sparkPulls > 0
				then string.format("Wishlist Spark needs %d more pulls.", sparkPulls - state.Pulls)
				else "The Wishlist Spark is not active." }
		end
		local heroCap = InventoryCapacity.HeroCap(profile.FortressTree)
		if InventoryCapacity.HeroCount(profile) + 1 > heroCap then
			DataManager.SendToast(player, string.format("Heroes full|%d max · Synthesize some", heroCap), "WARN")
			return { Success = false, Message = "Hero inventory full" }
		end
		state.Selections -= 1
		local uuid, hero = DataManager.CreateHeroFromSeed(state.Choice)
		profile.Heroes[uuid] = hero
		DataManager.PostBigPullNews(player, { hero })
		DataManager.SendToast(player, string.format("Wishlist Spark|%s joins your roster", hero.DisplayName), "SUCCESS")
		DataManager.SyncProfile(player)
		return { Success = true, Hero = hero, Message = hero.DisplayName .. " joins your roster" }
	end
	return { Success = false, Message = "Unknown request." }
end

local lastAnvilSparkClaim: { [Player]: number } = {}
Players.PlayerRemoving:Connect(function(player) lastAnvilSparkClaim[player] = nil end)

SetAnvilFocusFunc.OnServerInvoke = function(player: Player, focusChoice: any)
	local profile = ActiveProfiles[player]
	if not profile then return { Success = false, Message = "Profile not loaded" } end
	local ok, resolved = AnvilBanner.SetFocus(profile, focusChoice)
	if not ok or not resolved then
		return { Success = false, Message = "Choose a valid Gildforged Focus weapon type." }
	end
	DataManager.SyncProfile(player)
	local weaponId = AnvilBanner.ResolveWeaponId(resolved)
	local seed = weaponId and ArtifactCatalog.Seeds[weaponId]
	return { Success = true, Focus = resolved, DisplayName = seed and seed.DisplayName or resolved }
end

ClaimAnvilSparkFunc.OnServerInvoke = function(player: Player, choice: any)
	local now = os.clock()
	if now - (lastAnvilSparkClaim[player] or -99) < 1 then
		return { Success = false, Message = "Slow down." }
	end
	lastAnvilSparkClaim[player] = now
	local profile = ActiveProfiles[player]
	if not profile then return { Success = false, Message = "Profile not loaded" } end
	local weaponId = AnvilBanner.ResolveWeaponId(choice)
	if not weaponId then return { Success = false, Message = "Choose a Gildforged relic." } end
	local spark = AnvilBanner.EnsureSpark(profile)
	if spark.Selections <= 0 then
		return { Success = false, Message = string.format("Spark needs %d more pulls.", AnvilBanner.SPARK_COST - spark.Pulls) }
	end
	if not profile.Artifacts then profile.Artifacts = {} end
	local artifactCap = InventoryCapacity.ArtifactCap(profile.FortressTree)
	if InventoryCapacity.ArtifactCount(profile) + 1 > artifactCap then
		DataManager.SendToast(player, string.format("Artifacts full|%d max · Promote or free space", artifactCap), "WARN")
		return { Success = false, Message = "Artifact inventory full" }
	end
	local claimed, claimedId = AnvilBanner.ClaimSpark(profile, weaponId)
	if not claimed or not claimedId then
		return { Success = false, Message = "Couldn't claim the Spark." }
	end
	local ownedBefore = SummonCutsceneRules.CollectOwnedTemplates(profile.Artifacts)
	local uuid, artifact = DataManager.CreateArtifact(claimedId, 1, 8)
	profile.Artifacts[uuid] = artifact
	local newUUIDs = SummonCutsceneRules.StampNewMap(ownedBefore, { artifact })
	DataManager.SendToast(player, string.format("Spark|%s forged in your armory", artifact.DisplayName), "SUCCESS")
	DataManager.SyncProfile(player)
	DataManager.FirePremiumPackReveal(player, {
		PackKind = "ANVIL_SPARK",
		BannerId = "GILDED_ANVIL",
		Label = artifact.DisplayName,
		Items = { artifact },
		NewUUIDs = newUUIDs,
		FocusType = spark.Focus,
	})
	return { Success = true, Artifact = artifact }
end

-- Legacy endpoints cannot bypass confirmed previews.
function DataManager.SynthesizeHeroes(player: Player, _targetUUID: string, _fodderUUIDs: { string }, targetPlot: any?): (boolean, string)
	if not validateCallerPlotOwnership(player, targetPlot) then
		return false, "Plot ownership validation failed"
	end
	return false, "Use the Synthesis chamber to synthesize heroes."
end
function DataManager.PromoteHeroStar(player: Player, _targetUUID: string, _fodderUUIDs: { string }, targetPlot: any?): (boolean, string)
	if not validateCallerPlotOwnership(player, targetPlot) then
		return false, "Plot ownership validation failed"
	end
	return false, "Use the Promotion chamber to promote heroes."
end
SynthesizeHeroesFunc.OnServerInvoke = DataManager.SynthesizeHeroes
PromoteHeroStarFunc.OnServerInvoke = DataManager.PromoteHeroStar

local pendingCombatSync: { [Player]: any } = {}
local pit = PitService.new({
	GetProfile = function(player: Player) return ActiveProfiles[player] end,
	GenerateToken = function() return HttpService:GenerateGUID(false) end,
	Clock = os.clock,
	SyncProfile = function(player: Player, changed: any, removed: any)
		DataManager.SyncPitDelta(player, changed or {}, removed or {})
	end,
	SyncArtifacts = function(player: Player) DataManager.SyncProfile(player) end,
	SyncCombatXP = function(player: Player, uuid: string, _hero: any)
		if not pendingCombatSync[player] then
			pendingCombatSync[player] = {}
			task.delay(0.25, function()
				local pending = pendingCombatSync[player]
				pendingCombatSync[player] = nil
				local profile = ActiveProfiles[player]
				if pending and profile then
					local changed = {}
					for pendingUUID in pairs(pending) do
						if profile.Heroes[pendingUUID] then changed[pendingUUID] = profile.Heroes[pendingUUID] end
					end
					if next(changed) then DataManager.SyncPitDelta(player, changed, {}) end
				end
			end)
		end
		pendingCombatSync[player][uuid] = true
	end,
})
DataManager.PitService = pit
function DataManager.GrantCombatXP(player: Player, uuid: string, amount: number, maxGrant: number?): (boolean, any)
	-- Hero XP Potion (GDD §4.9). PitService still applies its per-grant cap: PitBalanceConfig's MaxGrant, or with the
	-- combat XP curve on (economy Step 7) the amount CombatXpRules gives, scaled by the potion here too.
	-- Rested XP (economy Step 8) replaces the potion while it is bigger; they never stack.
	local mult = math.max(PotionService.Multiplier(player, "HeroXP"), RestedXpService.Multiplier(player))
	return pit:GrantCombatXP(player, uuid, amount * mult, if maxGrant then maxGrant * mult else nil)
end
(PitRequestFunc :: RemoteFunction).OnServerInvoke = function(player: Player, command: any, payload: any, targetPlot: any?)
	if not validateCallerPlotOwnership(player, targetPlot) then
		return false, "Plot ownership validation failed"
	end
	-- Viewing the roster stays open; changing it needs The Pit unlocked (Phase 4 onboarding).
	if (command == "PREVIEW" or command == "COMMIT") and not OnboardingService.IsUnlocked(player, "Pit") then
		local message = OnboardingService.LockedMessage("Pit", player)
		return { Success = false, Message = message, Reason = message }
	end
	local response = pit:Request(player, command, payload)
	if command == "COMMIT" and type(response) == "table" and response.Success then
		OnboardingService.Report(player, "PitUsed", response.Result and response.Result.Action)
	end
	return response
end


--============================================================================
-- ARTIFACT & WEAPON MANAGEMENT (EQUIP, UNEQUIP & BLACKSMITH UPGRADE)
--============================================================================

function DataManager.GetArtifacts(player: Player): { [string]: ArtifactInstance }
	local profile = ActiveProfiles[player]
	if not profile then return {} end
	if not profile.Artifacts then profile.Artifacts = {} end
	return profile.Artifacts
end

function DataManager.EquipArtifact(player: Player, heroUUID: string, artifactUUID: string): (boolean, string?)
	local profile = ActiveProfiles[player]
	if not profile then return false, "Profile not loaded" end

	local hero = profile.Heroes[heroUUID]
	if not hero then return false, "Hero not found" end

	local artifact = profile.Artifacts and profile.Artifacts[artifactUUID]
	if not artifact then return false, "Artifact not found" end

	-- Enforce class archetype restrictions
	if not ArtifactCatalog.CanHeroEquip(hero.Archetype, artifact.Type) then
		local allowed = ArtifactCatalog.ArchetypeRestrictions[hero.Archetype]
		local allowedStr = allowed and table.concat(allowed, ", ") or "None"
		return false, string.format("%s (%s) cannot equip a %s! Permitted weapon types: %s", hero.DisplayName, hero.Archetype, artifact.Type, allowedStr)
	end

	-- Unequip from prior hero if held
	if artifact.EquippedHeroUUID and artifact.EquippedHeroUUID ~= heroUUID then
		local priorHero = profile.Heroes[artifact.EquippedHeroUUID]
		if priorHero then
			priorHero.EquippedArtifactUUID = nil
		end
	end

	-- Unequip existing artifact from target hero
	if hero.EquippedArtifactUUID and hero.EquippedArtifactUUID ~= artifactUUID then
		local oldArt = profile.Artifacts[hero.EquippedArtifactUUID]
		if oldArt then
			oldArt.EquippedHeroUUID = nil
		end
	end

	hero.EquippedArtifactUUID = artifactUUID
	artifact.EquippedHeroUUID = heroUUID

	DataManager.SyncProfile(player)
	DataManager.SendToast(player, string.format("Equipped|%s on %s", artifact.DisplayName, hero.DisplayName), "SUCCESS")
	return true, string.format("Equipped %s to %s", artifact.DisplayName, hero.DisplayName)
end

function DataManager.UnequipArtifact(player: Player, heroUUID: string): (boolean, string?)
	local profile = ActiveProfiles[player]
	if not profile then return false, "Profile not loaded" end

	local hero = profile.Heroes[heroUUID]
	if not hero then return false, "Hero not found" end

	if not hero.EquippedArtifactUUID then
		return false, "No artifact equipped on this hero"
	end

	local oldArt = profile.Artifacts and profile.Artifacts[hero.EquippedArtifactUUID]
	if oldArt then
		oldArt.EquippedHeroUUID = nil
	end
	hero.EquippedArtifactUUID = nil

	DataManager.SyncProfile(player)
	DataManager.SendToast(player, string.format("Unequipped|%s", hero.DisplayName), "INFO")
	return true, string.format("Unequipped weapon from %s", hero.DisplayName)
end

-- Locked artifacts can't be sold (and sell-all skips them). Returns the new lock state.
function DataManager.SetArtifactLocked(player: Player, artifactUUID: string, locked: boolean): (boolean, string?, boolean?)
	local profile = ActiveProfiles[player]
	if not profile then return false, "Profile not loaded", nil end
	local art = profile.Artifacts and profile.Artifacts[artifactUUID]
	if not art then return false, "Artifact not found", nil end
	art.Locked = locked
	DataManager.SyncProfile(player)
	return true, if locked then "Locked" else "Unlocked", locked
end

RequestEquipArtifactFunc.OnServerInvoke = function(player: Player, heroUUID: any, artifactUUID: any, targetPlot: any?)
	if not validateCallerPlotOwnership(player, targetPlot) then
		return false, "Plot ownership validation failed"
	end
	if type(heroUUID) ~= "string" or type(artifactUUID) ~= "string" then
		return false, "Invalid parameters"
	end
	return DataManager.EquipArtifact(player, heroUUID, artifactUUID)
end

RequestUnequipArtifactFunc.OnServerInvoke = function(player: Player, heroUUID: any, targetPlot: any?)
	if not validateCallerPlotOwnership(player, targetPlot) then
		return false, "Plot ownership validation failed"
	end
	if type(heroUUID) ~= "string" then
		return false, "Invalid parameters"
	end
	return DataManager.UnequipArtifact(player, heroUUID)
end

RequestToggleArtifactLockFunc.OnServerInvoke = function(player: Player, artifactUUID: any, locked: any, targetPlot: any?)
	if not validateCallerPlotOwnership(player, targetPlot) then
		return false, "Plot ownership validation failed", nil
	end
	if type(artifactUUID) ~= "string" or #artifactUUID > 64 or type(locked) ~= "boolean" then
		return false, "Invalid parameters", nil
	end
	return DataManager.SetArtifactLocked(player, artifactUUID, locked)
end

function DataManager.SellArtifacts(player: Player, artifactUUIDs: { string }): (boolean, string?, number?, number?)
	local profile = ActiveProfiles[player]
	if not profile then return false, "Profile not loaded", 0, 0 end
	if not profile.Artifacts then return false, "No artifacts found", 0, 0 end
	if type(artifactUUIDs) ~= "table" or #artifactUUIDs == 0 then
		return false, "No artifacts selected for sale", 0, 0
	end

	if #artifactUUIDs > InventoryCapacity.ArtifactCap(profile.FortressTree) then
		return false, "Too many artifacts selected", 0, 0
	end

	local totalGold = 0
	local soldCount = 0
	local toDelete = {}
	local seen: { [string]: boolean } = {}

	for _, uuid in ipairs(artifactUUIDs) do
		if type(uuid) ~= "string" then
			return false, "Invalid artifact id", 0, 0
		end
		if not seen[uuid] then
			seen[uuid] = true
			local art = profile.Artifacts[uuid]
			if art then
				if art.EquippedHeroUUID then
					DataManager.SendToast(player, string.format("Can't sell|%s is equipped", art.DisplayName), "WARN")
					return false, string.format("Cannot sell %s: weapon is equipped", art.DisplayName), 0, 0
				end
				if art.Locked then
					DataManager.SendToast(player, string.format("Can't sell|%s is locked", art.DisplayName), "WARN")
					return false, string.format("Cannot sell %s: weapon is locked", art.DisplayName), 0, 0
				end
				if ArtifactCatalog.IsGildforged(art) or (art.Rarity or 1) >= 8 then
					DataManager.SendToast(player, string.format("Can't sell|%s is Gildforged", art.DisplayName), "WARN")
					return false, string.format("Cannot sell %s: Gildforged weapons cannot be sold", art.DisplayName), 0, 0
				end
				local price = ArtifactCatalog.CalculateSellPrice(art.Rarity or 1, art.Star or 1, art.TemplateId)
				totalGold += price
				soldCount += 1
				table.insert(toDelete, uuid)
			end
		end
	end

	if soldCount == 0 then
		return false, "No valid artifacts selected", 0, 0
	end

	for _, uuid in ipairs(toDelete) do
		profile.Artifacts[uuid] = nil
	end

	profile.Currencies.Gold = (profile.Currencies.Gold or 0) + totalGold
	DataManager.SyncProfile(player)
	DataManager.SendToast(player, string.format("Sold %d|+%s Gold", soldCount, tostring(totalGold)), "SUCCESS")

	return true, string.format("Sold %d artifacts for %d Gold", soldCount, totalGold), totalGold, soldCount
end

function DataManager.UpgradeArtifact(player: Player, targetUUID: string, fodderUUIDs: { any }): (boolean, string?, number?)
 local profile=ActiveProfiles[player]
 if not profile then return false,"Profile not loaded",nil end
 local Promotion=require(ReplicatedStorage.Shared.Util.WeaponPromotion)
 local ok,message,star=Promotion.Promote(profile,targetUUID,fodderUUIDs)
 if ok then
  DataManager.SyncProfile(player,true)
  DataManager.SendToast(player,message,"SUCCESS")
 else
  -- The Forge UI does not show refusals itself, so say why (missing Gold, invalid donors...).
  DataManager.SendToast(player,message or "The promotion could not be completed.","WARN")
 end
 return ok,message,star
end

RequestSellArtifactsFunc.OnServerInvoke = function(player: Player, artifactUUIDs: any, targetPlot: any?)
	if not validateCallerPlotOwnership(player, targetPlot) then
		return false, "Plot ownership validation failed", 0, 0
	end
	if type(artifactUUIDs) ~= "table" then
		return false, "Invalid parameters", 0, 0
	end
	if not OnboardingService.Require(player, "Forge") then
		return false, OnboardingService.LockedMessage("Forge", player), 0, 0
	end
	local ok, message, gold, count = DataManager.SellArtifacts(player, artifactUUIDs)
	if ok then OnboardingService.Report(player, "ArtifactsSold") end -- the guide's Make room lesson
	return ok, message, gold, count
end

RequestUpgradeArtifactFunc.OnServerInvoke = function(player: Player, targetUUID: any, fodderUUIDs: any, targetPlot: any?)
	if not validateCallerPlotOwnership(player, targetPlot) then
		return false, "Plot ownership validation failed", nil
	end
	if type(targetUUID) ~= "string" or type(fodderUUIDs) ~= "table" then
		return false, "Invalid parameters", nil
	end
	if not OnboardingService.Require(player, "Forge") then -- toasts the unlock hint
		return false, OnboardingService.LockedMessage("Forge", player), nil
	end
	local ok, message, star = DataManager.UpgradeArtifact(player, targetUUID, fodderUUIDs)
	if ok then
		OnboardingService.Report(player, "ArtifactUpgraded")
	end
	return ok, message, star
end

-- The new workbench uses one authoritative, idempotent command endpoint. Legacy summon/sell
-- endpoints remain available; their changes are included in the next structural revision.
(ForgeWorkbenchRequest :: RemoteFunction).OnServerInvoke = function(player: Player, action: any, payload: any, targetPlot: any?)
	local profile = ActiveProfiles[player]
	if not profile then error("Profile is still loading. Please reopen the Forge.") end
	if not validateCallerPlotOwnership(player, targetPlot) then error("Plot ownership validation failed") end
	if action == "STATE" then
		return forgeTransactions.Read(profile)
	elseif action == "RECONCILE" then
		return forgeTransactions.Reconcile(profile, payload)
	elseif action ~= "EXECUTE" then
		error("Invalid Forge action")
	end
	local result, committed = forgeTransactions.Execute(profile, payload, OnboardingService.IsUnlocked(player, "Forge"))
	-- The mutation and its receipt are complete before synchronization can yield or call other systems.
	if committed then
		task.defer(function()
			if ActiveProfiles[player] ~= profile then return end
			local kind = payload.Kind
			DataManager.SyncProfile(player, kind == "UPGRADE" or kind == "LOCK")
			if kind == "UPGRADE" then
				OnboardingService.Report(player, "ArtifactUpgraded")
			elseif kind == "EQUIP" or kind == "EQUIP_BEST" then
				OnboardingService.Report(player, "ArtifactEquipped")
			end
		end)
	end
	return result
end

-- The banner rolls a tier and a weapon type, then a variant. Fail at server start, not after taking
-- a player's Gold, if any tier/type pair is missing a weapon.
for tier = 1, #ArtifactCatalog.RollRates do
	for _, weaponType in ipairs(ArtifactCatalog.ArchetypeTypes) do
		local std, enh = ArtifactCatalog.GetTierPair(tier, weaponType)
		assert(std and enh, string.format("ArtifactCatalog is missing a tier %d %s weapon", tier, weaponType))
	end
end

-- Legacy Gold banner summon is retired in favor of the Open Forge Anvil & 3D Pedestals (ForgeRollService).
function DataManager.SummonArtifact(player: Player, _pullCount: any): (boolean, string?, { any }?, number?)
	DataManager.SendToast(player, "Visit the Open Forge|Roll at the Anvil & buy from Pedestals", "INFO")
	return false, "Visit the Open Forge Anvil & Pedestals on your plot.", nil, 0
end

if RequestSummonArtifactFunc then
	RequestSummonArtifactFunc.OnServerInvoke = function(player: Player)
		return DataManager.SummonArtifact(player, 1)
	end
end

--============================================================================
-- 5. HERO ASSIGNMENT (SQUAD, FACILITIES, BENCH & AUTO-SWAP EXHAUSTED)
--============================================================================

-- Assignment tag -> profile.Facilities key for the Fortress Tree support facilities.
local FACILITY_BY_TAG: { [string]: string } = {
	FACILITY_GUARD_POST = "GuardPost",
	FACILITY_MARKET = "Market",
	FACILITY_TRAINING = "TrainingGrounds",
	FACILITY_GODS_BLESSING = "GodsBlessing",
}
local FACILITY_NAMES: { [string]: string } = {
	GuardPost = "The Outskirts Guard Post",
	Market = "The Market",
	TrainingGrounds = "The Training Grounds",
	GodsBlessing = "God's Blessing",
}

local function removeUUIDFromFacilities(profile: PlayerProfile, uuid: string)
	for _, fac in pairs(profile.Facilities) do
		for i = #fac.AssignedHeroUUIDs, 1, -1 do
			if fac.AssignedHeroUUIDs[i] == uuid then
				table.remove(fac.AssignedHeroUUIDs, i)
			end
		end
	end
end

-- The squad is locked while the Master or the squad is in the tower or the raid arena (the arena is
-- tower floor RaidConfig.FloorId), and during a floor transition. Returns the refusal and a code the
-- Squad window uses to show it as a modal ("SQUAD_LOCKED_TOWER" / "SQUAD_LOCKED_RAID"), or nil.
local function squadLockReason(player: Player): (string?, string?)
	local state = TowerFloorService.GetState(player)
	if not state then return nil, nil end
	local floor, squadFloor = state.FloorId or 0, state.SquadFloorId or 0
	if floor == RaidConfig.FloorId or squadFloor == RaidConfig.FloorId then
		return "You can't change your squad during a raid.", "SQUAD_LOCKED_RAID"
	end
	if floor ~= 0 or squadFloor ~= 0 or state.Pending ~= nil then
		return "You can't change your squad in the tower. Return home first.", "SQUAD_LOCKED_TOWER"
	end
	return nil, nil
end

AssignHeroRoleFunc.OnServerInvoke = function(player: Player, heroUUID: any, targetAssignment: any, targetPlot: any?)
	local nowAssign = os.clock()
	if nowAssign - (lastRoleAssign[player] or -math.huge) < 0.15 then
		return false, "Slow down."
	end
	lastRoleAssign[player] = nowAssign
	if not validateCallerPlotOwnership(player, targetPlot) then
		return false, "Plot ownership validation failed"
	end
	local profile = ActiveProfiles[player]
	if not profile then
		return false, "Profile not loaded"
	end

	-- No squad swaps in the tower or a raid: the squad smart actions, deploying a hero, or moving a
	-- deployed hero out. Bench and facility moves for heroes outside the squad still go through.
	local lockReason, lockCode = squadLockReason(player)
	if lockReason then
		local movesSquad = heroUUID == "AUTO_SWAP_EXHAUSTED" or heroUUID == "AUTO_BEST"
		if not movesSquad and type(targetAssignment) == "string" then
			movesSquad = string.find(targetAssignment, "^SQUAD_") ~= nil
		end
		if not movesSquad and type(heroUUID) == "string" then
			local current = profile.Heroes[heroUUID]
			movesSquad = current ~= nil and string.find(current.Assignment or "", "^SQUAD_SLOT_") ~= nil
		end
		if movesSquad then
			return false, lockReason, lockCode
		end
	end

	-- Special Smart Action from Document 4 Section 2.2: "AUTO_SWAP_EXHAUSTED"
	if heroUUID == "AUTO_SWAP_EXHAUSTED" then
		if not OnboardingService.Require(player, "Squad") then -- toasts the unlock hint
			return false, OnboardingService.LockedMessage("Squad", player)
		end
		local maxSlots = DataManager.MaxSquadSlots(profile)
		local swappedCount = 0
		local deployedAny = false

		-- 1. Bench any deployed hero still in a Coma
		for _, h in pairs(profile.Heroes) do
			if string.find(h.Assignment, "^SQUAD_SLOT_") and h.ComaUntilTimestamp > os.time() then
				h.Assignment = "BENCHED"
				swappedCount += 1
			end
		end

		-- 2. Fill empty squad slots (1..maxSlots) with highest-DPS rested Benched heroes
		for slot = 1, maxSlots do
			local slotName = ("SQUAD_SLOT_" .. slot) :: HeroAssignment
			local occupied = false
			for _, h in pairs(profile.Heroes) do
				if h.Assignment == slotName then
					occupied = true
					break
				end
			end
			if not occupied then
				local bestHero: HeroInstance? = nil
				local bestDPS = -1
				for _, h in pairs(profile.Heroes) do
					if h.Assignment == "BENCHED" and h.ComaUntilTimestamp <= os.time() then
						local _, _, dps = StatFormulas.GetEffectiveCombatStats(h, false, false, StatFormulas.GetEquippedArtifact(profile, h))
						if dps > bestDPS then
							bestDPS = dps
							bestHero = h
						end
					end
				end
				if bestHero then
					bestHero.Assignment = slotName
					swappedCount += 1
					deployedAny = true
				end
			end
		end

		if deployedAny then
			OnboardingService.Report(player, "SquadDeployed")
		end
		DataManager.SyncProfile(player)
		DataManager.SendToast(player, string.format("Squad rotated|%d swapped", swappedCount), "SUCCESS")
		return true, "Auto-swapped exhausted heroes"
	end

	-- "AUTO_BEST": deploy the strongest ready heroes (by Squad Power) from the squad and bench.
	-- Facility workers stay at work; resting heroes are benched.
	if heroUUID == "AUTO_BEST" then
		if not OnboardingService.Require(player, "Squad") then -- toasts the unlock hint
			return false, OnboardingService.LockedMessage("Squad", player)
		end
		local maxSlots = DataManager.MaxSquadSlots(profile)
		local mult = DataManager.GetTrainingMultiplier(player)
		local candidates: { { Hero: HeroInstance, Power: number } } = {}
		for _, h in pairs(profile.Heroes) do
			local inSquad = string.find(h.Assignment, "^SQUAD_SLOT_") ~= nil
			if inSquad or h.Assignment == "BENCHED" then
				h.Assignment = "BENCHED"
				if h.ComaUntilTimestamp <= os.time() then
					table.insert(candidates, { Hero = h, Power = StatFormulas.GetHeroPower(h, StatFormulas.GetEquippedArtifact(profile, h), mult) })
				end
			end
		end
		table.sort(candidates, function(a, b) return a.Power > b.Power end)
		local placed = math.min(maxSlots, #candidates)
		for slot = 1, placed do
			candidates[slot].Hero.Assignment = ("SQUAD_SLOT_" .. slot) :: HeroAssignment
		end
		OnboardingService.Report(player, "SquadDeployed")
		DataManager.SyncProfile(player)
		return true, string.format("Deployed your %d strongest ready heroes.", placed)
	end

	if type(heroUUID) ~= "string" or type(targetAssignment) ~= "string" then
		return false, "Invalid parameters"
	end

	local hero = profile.Heroes[heroUUID]
	if not hero then
		return false, "Hero not found"
	end

	if hero.ComaUntilTimestamp > os.time() and targetAssignment ~= "BENCHED" then
		return false, "Hero is in a Coma and must rest on the bench!"
	end

	-- Support facilities (Phase 4): locked until built in the Fortress Tree; worker slots include perks.
	local supportFacility = FACILITY_BY_TAG[targetAssignment]
	local isSquad = string.find(targetAssignment, "^SQUAD_SLOT_") ~= nil or targetAssignment == "SQUAD_AUTO"
	if isSquad and not OnboardingService.Require(player, "Squad") then -- toasts the unlock hint
		return false, OnboardingService.LockedMessage("Squad", player)
	end
	if supportFacility then
		if not OnboardingService.Require(player, "Facilities") then -- toasts the unlock hint
			return false, OnboardingService.LockedMessage("Facilities", player)
		end
		local facData = (profile.Facilities :: any)[supportFacility] :: FacilityData?
		if not facData or facData.Level <= 0 then
			return false, string.format("%s isn't built yet. Unlock it in Upgrades.", FACILITY_NAMES[supportFacility])
		end
		local perks = FortressTree.PerkBonuses(profile.FortressTree)
		local maxWorkers = StatFormulas.GetFacilityMaxWorkers(supportFacility, facData.Level, perks)
		local others = 0
		for _, uuid in ipairs(facData.AssignedHeroUUIDs) do
			if uuid ~= heroUUID then others += 1 end
		end
		if others >= maxWorkers then
			return false, string.format("%s is full! (Max %d at Lv.%d)", FACILITY_NAMES[supportFacility], maxWorkers, facData.Level)
		end
	end

	-- Validate the squad slot before touching facilities, so a refused move changes nothing.
	if string.find(targetAssignment, "^SQUAD_SLOT_") then
		local slotNum = tonumber(string.match(targetAssignment, "^SQUAD_SLOT_(%d+)$") or "")
		if not slotNum or slotNum < 1 or slotNum > DataManager.MaxSquadSlots(profile) then
			return false, "That squad slot isn't open yet."
		end
	end

	removeUUIDFromFacilities(profile, heroUUID)

	if targetAssignment == "BENCHED" then
		hero.Assignment = "BENCHED"
	elseif string.find(targetAssignment, "^SQUAD_SLOT_") then
		local slotNum = tonumber(string.match(targetAssignment, "^SQUAD_SLOT_(%d+)$") or "")
		local maxSlots = DataManager.MaxSquadSlots(profile)
		if not slotNum or slotNum < 1 or slotNum > maxSlots then
			return false, "Invalid squad slot"
		end
		local canonicalSlot = ("SQUAD_SLOT_" .. tostring(slotNum)) :: HeroAssignment
		local oldAssignment = hero.Assignment
		for _, h in pairs(profile.Heroes) do
			if h.Assignment == canonicalSlot and h.UUID ~= heroUUID then
				h.Assignment = (string.find(oldAssignment, "^SQUAD_SLOT_") and oldAssignment) or "BENCHED"
			end
		end
		hero.Assignment = canonicalSlot
	elseif targetAssignment == "SQUAD_AUTO" then
		local maxSlots = DataManager.MaxSquadSlots(profile)
		local placed = false
		for slot = 1, maxSlots do
			local slotTag = ("SQUAD_SLOT_" .. slot) :: HeroAssignment
			local hasUnit = false
			for _, h in pairs(profile.Heroes) do
				if h.Assignment == slotTag then
					hasUnit = true
					break
				end
			end
			if not hasUnit then
				hero.Assignment = slotTag
				placed = true
				break
			end
		end
		if not placed then
			return false, string.format("All %d Squad Slots are full!", maxSlots)
		end
	elseif supportFacility then
		hero.Assignment = targetAssignment :: HeroAssignment
		table.insert(((profile.Facilities :: any)[supportFacility] :: FacilityData).AssignedHeroUUIDs, heroUUID)
	else
		return false, "Unknown assignment target"
	end

	if isSquad then
		OnboardingService.Report(player, "SquadDeployed")
	elseif supportFacility then
		OnboardingService.Report(player, "FacilityAssigned", supportFacility)
	end

	DataManager.SyncProfile(player)
	return true, string.format("Assigned %s -> %s", hero.DisplayName, hero.Assignment)
end

--============================================================================
-- 6. FACILITY INTERACTIONS (COLLECT & UPGRADE)
--============================================================================

FacilityInteractEvent.OnServerEvent:Connect(function(player: Player, action: any, param: any, targetPlot: any?)
	if not validateCallerPlotOwnership(player, targetPlot) then
		return
	end
	local profile = ActiveProfiles[player]
	if not profile or type(action) ~= "string" then
		return
	end

	if action == "UPGRADE_FACILITY" then
		-- Retired in Phase 4: facilities are unlocked and levelled only through the Fortress Tree.
		DataManager.SendToast(player, "Upgrades|Level facilities at the Architect's Table", "INFO")

	elseif action == "DEV_GRANT_RESOURCES" then
		-- Prototype helper so testers can also test mid/late-game features immediately if desired
		if not game:GetService("RunService"):IsStudio() then return end
		profile.Currencies.Gold += 25000
		profile.Currencies.Gems += 5000
		profile.PitMaterials.PromotionStone = (profile.PitMaterials.PromotionStone or 0) + 20
		OnboardingService.UnlockAll(player)
		DataManager.SendToast(player, "[Prototype Boost] +25k Gold, +5k Gems, +20 Promotion Stones, all systems unlocked!", "SUCCESS")
		DataManager.SyncProfile(player)
	end
end)

-- Studio-only chat commands:
--   * `/summon <hero|weapon> [1-7]` grants any HeroCatalog hero or ArtifactCatalog weapon.
--   * `/weapon <id|name|archetype|gild> [1-7]` (alias `/summonweapon`) grants any weapon at 1..7★.
if game:GetService("RunService"):IsStudio() then
	local function normalizeWeaponQuery(text: string): string
		return (string.gsub(string.lower(text), "[^%w]+", ""))
	end

	local function resolveWeaponSeedId(query: string): string?
		local q = string.lower((string.gsub(query, "^%s*(.-)%s*$", "%1")))
		if q == "" then
			return nil
		end
		if ArtifactCatalog.Seeds[q] then
			return q
		end
		if ArtifactCatalog.Seeds["art_" .. q] then
			return "art_" .. q
		end
		if ArtifactCatalog.Seeds["art_gild_" .. q] then
			return "art_gild_" .. q
		end
		local byArchetype = AnvilBanner.ResolveWeaponId(string.upper(q))
		if byArchetype and ArtifactCatalog.Seeds[byArchetype] then
			return byArchetype
		end

		local qNorm = normalizeWeaponQuery(q)
		for _, id in ArtifactCatalog.AnvilOrder do
			local seed = ArtifactCatalog.Seeds[id]
			if seed and (string.lower(seed.DisplayName) == q or normalizeWeaponQuery(seed.DisplayName) == qNorm) then
				return id
			end
		end
		for _, id in ArtifactCatalog.CatalogOrder do
			local seed = ArtifactCatalog.Seeds[id]
			if seed and (string.lower(seed.DisplayName) == q or normalizeWeaponQuery(seed.DisplayName) == qNorm) then
				return id
			end
		end

		local function matchOrdered(list: { string }): string?
			for _, id in list do
				local seed = ArtifactCatalog.Seeds[id]
				if seed then
					local dnNorm = normalizeWeaponQuery(seed.DisplayName)
					local idNorm = normalizeWeaponQuery((string.gsub(id, "^art_gild_", "")))
					if string.sub(dnNorm, 1, #qNorm) == qNorm or string.sub(idNorm, 1, #qNorm) == qNorm then
						return id
					end
				end
			end
			for _, id in list do
				local seed = ArtifactCatalog.Seeds[id]
				if seed then
					local dnNorm = normalizeWeaponQuery(seed.DisplayName)
					if string.find(dnNorm, qNorm, 1, true) or string.find(string.lower(id), q, 1, true) then
						return id
					end
				end
			end
			return nil
		end

		return matchOrdered(ArtifactCatalog.AnvilOrder) or matchOrdered(ArtifactCatalog.CatalogOrder)
	end

	local function grantDevWeapons(player: Player, profile: PlayerProfile, rawArgs: string): boolean
		local trimmed = string.match(rawArgs, "^%s*(.-)%s*$") or ""
		if trimmed == "" then
			return false
		end

		local star = 1
		local query = trimmed
		local qPart, starStr = string.match(trimmed, "^(.-)%s+([1-7])$")
		if qPart and starStr then
			query = qPart
			star = tonumber(starStr) or 1
		end

		local qLower = string.lower(query)
		local seedIds: { string }
		local isBatch = qLower == "gild" or qLower == "allgild" or qLower == "anvil"
		if isBatch then
			seedIds = table.clone(ArtifactCatalog.AnvilOrder)
		else
			local resolved = resolveWeaponSeedId(query)
			if not resolved then
				return false
			end
			seedIds = { resolved }
		end

		if not profile.Artifacts then
			profile.Artifacts = {}
		end
		local artifactCap = InventoryCapacity.ArtifactCap(profile.FortressTree)
		if InventoryCapacity.ArtifactCount(profile) + #seedIds > artifactCap then
			DataManager.SendToast(player, string.format("Artifacts full|%d max · Free %d slot%s first", artifactCap, #seedIds, if #seedIds == 1 then "" else "s"), "WARN")
			return true
		end

		local names = {}
		for _, id in seedIds do
			local seed = ArtifactCatalog.Seeds[id]
			local uuid, artifact = DataManager.CreateArtifact(id, star, seed and seed.RarityTier or 1)
			profile.Artifacts[uuid] = artifact
			table.insert(names, artifact.DisplayName)
		end

		local summary = if isBatch
			then string.format("%d Gildforged weapons (%d★)", #names, star)
			else string.format("%s (%d★)", table.concat(names, ", "), star)
		DataManager.SendToast(player, "[Dev] Summoned " .. summary, "SUCCESS")
		DataManager.SyncProfile(player)
		return true
	end

	local weaponCommand = Instance.new("TextChatCommand")
	weaponCommand.Name = "DevSummonWeapon"
	weaponCommand.PrimaryAlias = "/weapon"
	weaponCommand.SecondaryAlias = "/summonweapon"
	weaponCommand.Parent = game:GetService("TextChatService")
	weaponCommand.Triggered:Connect(function(source: TextSource, message: string)
		local player = Players:GetPlayerByUserId(source.UserId)
		local profile = player and ActiveProfiles[player]
		if not player or not profile then return end

		local rawArgs = string.match(message, "^%S+%s*(.-)%s*$") or ""
		if not grantDevWeapons(player, profile, rawArgs) then
			DataManager.SendToast(player, "Usage: /weapon <id|name|gild> [1-7], e.g. /weapon wyrmheart 7", "WARN")
		end
	end)

	local summonCommand = Instance.new("TextChatCommand")
	summonCommand.Name = "DevSummonHero"
	summonCommand.PrimaryAlias = "/summon"
	summonCommand.Parent = game:GetService("TextChatService")
	summonCommand.Triggered:Connect(function(source: TextSource, message: string)
		local player = Players:GetPlayerByUserId(source.UserId)
		local profile = player and ActiveProfiles[player]
		if not player or not profile then return end

		local rawArgs = string.match(message, "^%S+%s*(.-)%s*$") or ""
		local arg = string.lower(string.match(rawArgs, "^(%S+)") or "")
		local seedId = if HeroCatalog.Seeds[arg] then arg else "hero_" .. arg
		if arg ~= "" and not HeroCatalog.Seeds[seedId] then
			for id, seed in HeroCatalog.Seeds do
				if string.lower(seed.DisplayName) == arg then
					seedId = id
					break
				end
			end
		end
		if arg ~= "" and not HeroCatalog.Seeds[seedId] then
			if grantDevWeapons(player, profile, rawArgs) then
				return
			end
		end
		if arg == "" or not HeroCatalog.Seeds[seedId] then
			DataManager.SendToast(player, "Usage: /summon <hero|weapon>, e.g. /summon edis or /weapon wyrmheart", "WARN")
			return
		end
		local heroCap = InventoryCapacity.HeroCap(profile.FortressTree)
		if InventoryCapacity.HeroCount(profile) + 1 > heroCap then
			DataManager.SendToast(player, string.format("Heroes full|%d max · Synthesize some", heroCap), "WARN")
			return
		end

		local uuid, hero = DataManager.CreateHeroFromSeed(seedId)
		profile.Heroes[uuid] = hero
		DataManager.SendToast(player, string.format("[Dev] Summoned %s", hero.DisplayName), "SUCCESS")
		DataManager.SyncProfile(player)
	end)

	-- Studio-only chat command: `/mirrorpull [1|10]` runs Gilded Mirror pulls as if a Robux pack was bought
	-- (ProductIds are 0 until the products exist), so the ten-pull floor and the Spark can be tested.
	local mirrorCommand = Instance.new("TextChatCommand")
	mirrorCommand.Name = "DevMirrorPull"
	mirrorCommand.PrimaryAlias = "/mirrorpull"
	mirrorCommand.Parent = game:GetService("TextChatService")
	mirrorCommand.Triggered:Connect(function(source: TextSource, message: string)
		local player = Players:GetPlayerByUserId(source.UserId)
		local profile = player and ActiveProfiles[player]
		if not player or not profile then return end
		local count = if string.match(message, "^%S+%s+10") then 10 else 1
		local ownedBefore = SummonCutsceneRules.CollectOwnedTemplates(profile.Heroes)
		local summoned = DataManager.RollMirrorSummons(player, count)
		local newUUIDs = SummonCutsceneRules.StampNewMap(ownedBefore, summoned)
		local names = {}
		for _, hero in summoned do table.insert(names, hero.DisplayName) end
		local spark = MirrorBanner.EnsureSpark(profile)
		DataManager.SendToast(player, string.format("[Dev] %s · Spark %d/%d (%d to pick)", table.concat(names, ", "),
			spark.Pulls, HeroCatalog.MirrorBanner.SparkPulls, spark.Selections), "SUCCESS")
		DataManager.SyncProfile(player)
		DataManager.FirePremiumPackReveal(player, {
			PackKind = "GILDED_MIRROR",
			BannerId = "GILDED_MIRROR",
			Label = "The Gilded Mirror",
			Items = summoned,
			NewUUIDs = newUUIDs,
		})
	end)

	-- Studio-only chat command: `/anvilpull [1|10] [focus]` simulates Gilded Anvil Robux pack pulls.
	local anvilCommand = Instance.new("TextChatCommand")
	anvilCommand.Name = "DevAnvilPull"
	anvilCommand.PrimaryAlias = "/anvilpull"
	anvilCommand.Parent = game:GetService("TextChatService")
	anvilCommand.Triggered:Connect(function(source: TextSource, message: string)
		local player = Players:GetPlayerByUserId(source.UserId)
		local profile = player and ActiveProfiles[player]
		if not player or not profile then return end
		local count = if string.match(message, "^%S+%s+10") then 10 else 1
		local focusArg = string.match(message, "^%S+%s+%d+%s+(%S+)") or string.match(message, "^%S+%s+(%a%S+)")
		if focusArg then
			AnvilBanner.SetFocus(profile, string.upper(focusArg))
		end
		local ownedBefore = SummonCutsceneRules.CollectOwnedTemplates(profile.Artifacts)
		local summoned, ok, err = DataManager.RollAnvilSummons(player, count)
		if not ok then
			DataManager.SendToast(player, "[Dev] " .. tostring(err), "WARN")
			return
		end
		local newUUIDs = SummonCutsceneRules.StampNewMap(ownedBefore, summoned)
		local names = {}
		for _, art in summoned do table.insert(names, art.DisplayName) end
		local spark = AnvilBanner.EnsureSpark(profile)
		DataManager.SendToast(player, string.format("[Dev] %s · Focus %s · Spark %d/%d (%d to pick)", table.concat(names, ", "),
			spark.Focus, spark.Pulls, AnvilBanner.SPARK_COST, spark.Selections), "SUCCESS")
		DataManager.SyncProfile(player)
		DataManager.FirePremiumPackReveal(player, {
			PackKind = "GILDED_ANVIL",
			BannerId = "GILDED_ANVIL",
			Label = "The Gilded Anvil",
			Items = summoned,
			NewUUIDs = newUUIDs,
			FocusType = spark.Focus,
		})
	end)

	-- Studio-only chat command: `/floors [n]` sets the caller's tower progress so floors 1..n are open
	-- (floors before n count as cleared, along with their Biome Bosses). No argument unlocks all 50.
	-- It sets progress exactly, so a lower n locks floors again for testing early-game flows.
	local floorCount = TowerFloorConfig.FloorCount
	local floorsCommand = Instance.new("TextChatCommand")
	floorsCommand.Name = "DevUnlockFloors"
	floorsCommand.PrimaryAlias = "/floors"
	floorsCommand.SecondaryAlias = "/unlockfloors"
	floorsCommand.Parent = game:GetService("TextChatService")
	floorsCommand.Triggered:Connect(function(source: TextSource, message: string)
		local player = Players:GetPlayerByUserId(source.UserId)
		local profile = player and ActiveProfiles[player]
		if not player or not profile then return end

		local arg = string.match(message, "^%S+%s+(%S+)")
		local target = if arg then tonumber(arg) else floorCount
		if not target or target ~= target or target < 1 or target > floorCount or target % 1 ~= 0 then
			DataManager.SendToast(player, string.format("Usage: /floors [1-%d], e.g. /floors 25", floorCount), "WARN")
			return
		end

		local cleared = target - 1
		profile.MaxFloorReached = target
		profile.HighestClearedFloor = cleared
		profile.HighestClearedBiomeBoss = cleared // 5
		DataManager.SendToast(player, string.format("[Dev] Floors 1-%d unlocked", target), "SUCCESS")
		DataManager.SyncProfile(player)
	end)
end

function DataManager.GetMarketMultiplier(player: Player): number
	local profile = ActiveProfiles[player]
	if not profile or not profile.Facilities or not profile.Facilities.Market then return 1.0 end
	local market = profile.Facilities.Market
	local sumLabor = 0
	local now = os.time()
	for _, uuid in ipairs(market.AssignedHeroUUIDs) do
		local hero = profile.Heroes[uuid]
		if hero and (hero.ComaUntilTimestamp or 0) <= now then
			sumLabor += StatFormulas.GetEffectiveLabor(hero, "FACILITY_MARKET")
		end
	end
	return StatFormulas.GetMarketLootMultiplier(market.Level, sumLabor, FortressTree.PerkBonuses(profile.FortressTree))
end

-- Gold multiplier from Roblox friends in this server (GDD §4.8); stacks with the Market.
function DataManager.GetFriendBoostMultiplier(player: Player): number
	return RewardsService.GetFriendBoostMultiplier(player)
end

-- Multiplier from a running potion boost (GDD §4.9): "Gold", "Gems", "HeroXP" or "PassXP". 1 when off.
function DataManager.GetPotionMultiplier(player: Player, effect: string): number
	return PotionService.Multiplier(player, effect)
end

-- Battle Pass XP for a gameplay action (a key of BattlePassConfig.Xp).
function DataManager.AddPassXp(player: Player, source: string, count: number?)
	BattlePassService.AddXp(player, source, count)
end

-- Unlocks this season's premium Battle Pass row (ShopService, from a granted receipt). Returns the toast line.
function DataManager.UnlockPremiumPass(player: Player): string
	return BattlePassService.UnlockPremium(player)
end

function DataManager.GetTrainingMultiplier(player: Player): number
	local profile = ActiveProfiles[player]
	if not profile or not profile.Facilities or not profile.Facilities.TrainingGrounds then return 1.0 end
	local training = profile.Facilities.TrainingGrounds
	local sumLabor = 0
	local now = os.time()
	for _, uuid in ipairs(training.AssignedHeroUUIDs) do
		local hero = profile.Heroes[uuid]
		if hero and (hero.ComaUntilTimestamp or 0) <= now then
			sumLabor += StatFormulas.GetEffectiveLabor(hero, "FACILITY_TRAINING")
		end
	end
	return StatFormulas.GetTrainingCombatMultiplier(training.Level, sumLabor, FortressTree.PerkBonuses(profile.FortressTree))
end

function DataManager.RecordBiomeBossClear(player: Player, bossTier: number)
	local profile = ActiveProfiles[player]
	if not profile then return end
	DataManager.EnsureFacilities(profile)
	local currentTier = profile.HighestClearedBiomeBoss or 0
	if bossTier > currentTier then
		profile.HighestClearedBiomeBoss = bossTier
		profile.HighestClearedFloor = math.max(profile.HighestClearedFloor or 0, bossTier * 5)
		DataManager.SendToast(player, string.format("Biome boss down|Floor %d · Guard Post Gold up", bossTier * 5), "SUCCESS")
		DataManager.SyncProfile(player)
	end
end

function DataManager.GetPassiveGoldRate(player: Player): number
	local profile = ActiveProfiles[player]
	if not profile or not profile.Facilities or not profile.Facilities.GuardPost then return 0 end
	local guardPost = profile.Facilities.GuardPost
	local sumLabor = 0
	local now = os.time()
	for _, uuid in ipairs(guardPost.AssignedHeroUUIDs) do
		local hero = profile.Heroes[uuid]
		if hero and (hero.ComaUntilTimestamp or 0) <= now then
			sumLabor += StatFormulas.GetEffectiveLabor(hero, "FACILITY_GUARD_POST")
		end
	end
	local bossTier = profile.HighestClearedBiomeBoss or 0
	local rate = StatFormulas.GetPassiveGoldRate(guardPost.Level, sumLabor, bossTier, FortressTree.PerkBonuses(profile.FortressTree))
	return DataManager.GuardPostRate(player, profile, rate)
end

-- Economy Step 12 (GuardPostFrontierShare, player key): the Guard Post's Gold per minute given its labor-formula
-- rate, raised to the player's share of frontier income when that pays more. Online ticks and the offline claim use it.
function DataManager.GuardPostRate(player: Player, profile: any, formulaRate: number): number
	local guardPost = profile.Facilities and profile.Facilities.GuardPost
	local level = guardPost and guardPost.Level or 0
	return GuardPostIncome.Rate(formulaRate, level, EconomyTuning:Get("GuardPostFrontierShare", player), profile.HighestClearedFloor)
end

-- Onboarding events reported by systems outside DataManager (tower floor clears).
function DataManager.ReportProgress(player: Player, eventName: string, detail: (string | number)?)
	OnboardingService.Report(player, eventName, detail)
end

-- The Rival Master lesson is due for this player (RivalLesson.server.luau, A7).
function DataManager.RivalLessonDue(player: Player): boolean
	local profile = ActiveProfiles[player]
	return profile ~= nil and OnboardingService.RivalLessonDue(profile)
end

-- A one-time first-session moment (the first Ultimate, the first boss): true once per profile.
function DataManager.ClaimGuideMoment(player: Player, fact: string): boolean
	return OnboardingService.ClaimMoment(player, fact)
end

-- First-session funnel milestones that are not guide events (OnboardingFunnel).
function DataManager.ReportMilestone(player: Player, name: string)
	OnboardingService.Milestone(player, name)
end

function DataManager.IsUnlocked(player: Player, key: string): boolean
	return OnboardingService.IsUnlocked(player, key)
end

function DataManager.LockedMessage(key: string, player: Player?): string
	return OnboardingService.LockedMessage(key, player)
end

OnboardingService.Init({
	GetProfile = function(player: Player) return ActiveProfiles[player] end,
	SendToast = DataManager.SendToast,
	SyncProfile = function(player: Player) DataManager.SyncProfile(player) end,
	SyncRemote = OnboardingSyncEvent,
	PitLesson = function(profile: any, promotion: boolean, synthesis: boolean): string?
		if not promotion and not synthesis then return nil end
		local donorId: string? = nil
		if synthesis then
			for id, hero in profile.Heroes do
				if pit:DonorStatus(profile, hero).EligibleDonor then donorId = id; break end
			end
		end
		for id, hero in profile.Heroes do
			if not string.match(hero.Assignment or "", "^SQUAD_SLOT_%d+$") or not pit:RecipientStatus(profile, hero).Eligible then continue end
			if promotion and hero.Level >= StatFormulas.GetMaxLevel(hero.Stars) then
				local preview = pit:Build(profile, { Action = "PROMOTION", Recipient = id })
				if preview.CanCommit then return "Promotion" end
			elseif donorId and hero.Level < StatFormulas.GetMaxLevel(hero.Stars) then
				local preview = pit:Build(profile, { Action = "SYNTHESIS", Recipient = id, Donors = { donorId } })
				if preview.CanCommit then return "Synthesis" end
			end
		end
		return nil
	end,
})

FortressTreeService.Init({
	GetProfile = function(player: Player) return ActiveProfiles[player] end,
	SendToast = DataManager.SendToast,
	SyncProfile = function(player: Player) DataManager.SyncProfile(player) end,
	IsUnlocked = OnboardingService.IsUnlocked,
	Report = OnboardingService.Report,
	UnlockRemote = UnlockTreeNodeFunc,
})

RewardsService.Init({
	GetProfile = function(player: Player) return ActiveProfiles[player] end,
	Tuning = function(key: string, player: Player) return EconomyTuning:Get(key, player) end,
	SendToast = DataManager.SendToast,
	SyncProfile = function(player: Player) DataManager.SyncProfile(player, true) end,
	-- Claiming free rewards earns Battle Pass XP (codes do not).
	OnClaim = function(player: Player, action: string, count: number?)
		local source = if action == "CLAIM_DAILY" then "DailyClaim" elseif action == "CLAIM_WEEKLY" then "WeeklyClaim"
			elseif action == "CLAIM_PLAYTIME" then "PlaytimeClaim" else nil
		if source then BattlePassService.AddXp(player, source, count) end
	end,
})

PotionService.Init({
	GetProfile = function(player: Player) return ActiveProfiles[player] end,
	SendToast = DataManager.SendToast,
	SyncProfile = function(player: Player) DataManager.SyncProfile(player, true) end,
})

-- Rested XP (economy Step 8): accrues per UTC day away, drains on tower floors, multiplies combat XP.
RestedXpService.Init({
	GetProfile = function(player: Player) return ActiveProfiles[player] end,
	Get = function(key: string, player: Player) return EconomyTuning:Get(key, player) end,
	OnTowerFloor = function(player: Player): boolean
		local floorId = TowerFloorService.GetState(player).FloorId
		return type(floorId) == "number" and floorId >= 1 and floorId <= TowerFloorConfig.FloorCount
	end,
	Ready = function(player: Player): boolean return EconomyTuning:HasSnapshot(player) end,
})

-- Weapon Reforge (GDD §7.6): the Runesmith's Anvil on the Commons. An enchantment changes hero stats, and the
-- progression sync refreshes the deployed heroes' stats.
ReforgeService.Init({
	GetProfile = function(player: Player) return ActiveProfiles[player] end,
	SyncProfile = function(player: Player) DataManager.SyncProfile(player, true) end,
	ReportOnboarding = function(player: Player, eventName: string) OnboardingService.Report(player, eventName) end,
})

ForgeRollService.Init({
	GetProfile = function(player: Player) return ActiveProfiles[player] end,
	SyncProfile = function(player: Player, progressionOnly: boolean?) DataManager.SyncProfile(player, progressionOnly) end,
	SendToast = DataManager.SendToast,
	CreateArtifact = DataManager.CreateArtifact,
	IsUnlocked = OnboardingService.IsUnlocked,
	StarterWeaponType = OnboardingService.StarterWeaponType,
	ReportOnboarding = OnboardingService.Report,
	ProgressBattlePass = function(player: Player, key: string, count: number) BattlePassService.Progress(player, key, count) end,
	PostNews = NewsService.Post,
	ArtifactRemotes = ArtifactRemotes :: Folder,
})

BattlePassService.Init({
	GetProfile = function(player: Player) return ActiveProfiles[player] end,
	SendToast = DataManager.SendToast,
	SyncProfile = function(player: Player) DataManager.SyncProfile(player, true) end,
	XpMultiplier = function(player: Player) return PotionService.Multiplier(player, "PassXP") end,
	HeroSpace = function(player: Player): number
		local profile = ActiveProfiles[player]
		if not profile then return 0 end
		return math.max(0, InventoryCapacity.HeroCap(profile.FortressTree) - InventoryCapacity.HeroCount(profile))
	end,
	-- Battle Pass heroes (Reward.Heroes): a new 1★ hero each. Not capped here: a claim checks HeroSpace first, and
	-- the season rollover delivers a pass hero even past the cap rather than lose it.
	GrantHeroes = function(player: Player, templateIds: { string }): { string }
		local profile = ActiveProfiles[player]
		local names = {}
		if not profile then return names end
		-- The pass's own toast names the hero (RewardRules.Describe), so there is no second toast here.
		for _, templateId in templateIds do
			if HeroCatalog.Seeds[templateId] then
				local uuid, hero = DataManager.CreateHeroFromSeed(templateId)
				profile.Heroes[uuid] = hero
				table.insert(names, hero.DisplayName)
			end
		end
		return names
	end,
})

AnnouncementService.Init({
	GetProfile = function(player: Player) return ActiveProfiles[player] end,
	SendTo = NewsService.SendTo,
})

NewsService.Init({
	SendToast = DataManager.SendToast,
	SeenUpdate = AnnouncementService.MarkSeen,
	VisitFloor = function(player: Player, floorId: number) TowerFloorService.VisitFloor(player, floorId) end,
	IsTransitioning = TowerFloorService.IsTransitioning,
	FloorOf = function(player: Player): number return TowerFloorService.GetState(player).FloorId end,
})

NotorietyService.Init({
	GetProfile = function(player: Player) return ActiveProfiles[player] end,
	PushBoards = NewsService.PushBoards,
})

--============================================================================
-- 7. PLAYER LIFECYCLE INITIALIZATION
--============================================================================

local AUTOSAVE_SECONDS = 120
local persistentPlayers: { [Player]: boolean } = {}
local releasedPlayers: { [Player]: boolean } = {}
local savesInFlight = 0 -- releases still writing; BindToClose waits for these

-- Another server took the session (this one stopped refreshing the lock for longer than
-- ProfileCodec.LockTimeoutSeconds). Nothing more this server does can be saved, so stop saving and
-- send the player out to rejoin rather than let them keep playing unsaved.
local function onLockLost(player: Player)
	if releasedPlayers[player] then return end
	releasedPlayers[player] = true
	warn(`[DataManager] {player.UserId} lost the profile lock; kicking so they rejoin with their saved data`)
	if player.Parent == Players then
		player:Kick("Your save was opened on another server. Please rejoin.")
	end
end

-- Checkpoint save for purchases and other high-value grants. Keeps the session lock. Returns
-- whether the profile was written. Does nothing once the player's session is released.
-- One save per player at a time. Overlapping saves of one key pile into the DataStore's same-key
-- write queue (6 s throttle); a save requested while another runs waits for it, then writes the
-- latest profile itself, so callers that need a confirmed save (receipts) still get one.
local saveInProgress: { [Player]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local SAVE_WAIT_LIMIT = 30
function DataManager.SaveProfile(player: Player): boolean
	local waitedFrom = os.clock()
	while saveInProgress[player] and os.clock() - waitedFrom < SAVE_WAIT_LIMIT do
		task.wait(0.1)
	end
	local profile = ActiveProfiles[player]
	if not profile or not persistentPlayers[player] or releasedPlayers[player] then return false end
	saveInProgress[player] = true
	local ok, saved, lockLost = pcall(ProfilePersistence.Save, player.UserId, profile, false)
	saveInProgress[player] = nil
	if not ok then
		warn("[DataManager] SaveProfile error:", saved)
		saved, lockLost = false, false
	end
	if lockLost then onLockLost(player) end
	return saved
end

-- True when this player's profile is written to the DataStore (false in Studio without API access).
function DataManager.IsPersistent(player: Player): boolean
	return persistentPlayers[player] == true
end

local function releaseProfile(player: Player)
	if releasedPlayers[player] then return end
	releasedPlayers[player] = true
	local profile = ActiveProfiles[player]
	if profile and persistentPlayers[player] then
		savesInFlight += 1
		ProfilePersistence.Save(player.UserId, profile, true)
		savesInFlight -= 1
	end
end

local function onPlayerAdded(player: Player)
	local loaded = ProfilePersistence.Load(player.UserId, function() return player.Parent == Players end)
	if not loaded.Ok then
		if player.Parent == Players then player:Kick("Could not load your save. Please rejoin. (" .. tostring(loaded.Reason) .. ")") end
		return
	end
	if player.Parent ~= Players then
		-- Left while loading: release the claimed session lock (even for a brand-new nil profile) so
		-- the player is not locked out for LockTimeoutSeconds if they rejoin immediately.
		if loaded.Persistent then
			savesInFlight += 1
			ProfilePersistence.Save(player.UserId, loaded.Data, true)
			savesInFlight -= 1
		end
		return
	end

	local profile = if type(loaded.Data) == "table" then loaded.Data else createDefaultPlayerProfile()
	PitService.EnsureDefaults(profile)
	DataManager.EnsureFacilities(profile)
	ProfileMigrations.Run(profile)
	OnboardingService.EnsureState(profile)
	FortressTreeService.ApplyLevels(profile)
	RewardsService.EnsureState(profile)
	RewardsService.ResetPlaytime(profile)
	PotionService.EnsureState(profile)
	BattlePassService.EnsureState(profile)
	ReforgeService.EnsureState(profile)
	ForgeRollRules.EnsureState(profile)
	ActiveProfiles[player] = profile
	persistentPlayers[player] = loaded.Persistent or nil
	releasedPlayers[player] = nil
	DataManager.ApplySettingsAttributes(player, profile.Settings)
	NotorietyService.Refresh(player)
	if (_G :: any).DonatedLeaderboard and (_G :: any).DonatedLeaderboard.SyncFromProfile then
		(_G :: any).DonatedLeaderboard.SyncFromProfile(player.UserId, profile.TotalRobuxDonated or 0)
	end
	-- Claim the new player's record right away so the first visit survives a crash.
	if loaded.Persistent and not loaded.Data then task.spawn(DataManager.SaveProfile, player) end

	-- The welcome-back Guard Post claim reads the player's tuning (GuardPostFrontierShare, economy Step 12): give the
	-- snapshot a few seconds to arrive if it hasn't yet. LastLogoutTimestamp is only written by the claim or a logout.
	if EconomyTuning:HasSnapshot(player) then
		OfflineRewardService.ProcessLoginRewards(player, profile, DataManager)
	else
		task.spawn(function()
			local started = os.clock()
			while not EconomyTuning:HasSnapshot(player) and os.clock() - started < 8 and ActiveProfiles[player] == profile do
				task.wait(0.25)
			end
			if ActiveProfiles[player] == profile then
				OfflineRewardService.ProcessLoginRewards(player, profile, DataManager)
			end
		end)
	end

	local characterSynced = false
	player.CharacterAdded:Connect(function(char)
		task.wait(0.2)
		characterSynced = true
		DataManager.ResyncProfile(player) -- a respawn resends the whole profile
		DataManager.SyncProfile(player)
	end)

	-- Only when no CharacterAdded sync covered the join: both used to send a full profile back to back.
	task.delay(0.5, function()
		if ActiveProfiles[player] == profile and not characterSynced then
			DataManager.SyncProfile(player)
		end
	end)
end

for _, p in ipairs(Players:GetPlayers()) do
	task.spawn(onPlayerAdded, p)
end
Players.PlayerAdded:Connect(onPlayerAdded)

Players.PlayerRemoving:Connect(function(player: Player)
	local profile = ActiveProfiles[player]
	if profile then
		OfflineRewardService.RecordLogout(player, profile)
		RewardsService.ResetPlaytime(profile)
	end
	NotorietyService.Forget(player)
	releaseProfile(player)
	if profile then forgeTransactions.Forget(profile) end
	pit:Forget(player)
	FortressTreeService.Forget(player)
	ForgeRollService.Forget(player)
	lastLeaderstatsWrite[player] = nil
	pendingCombatSync[player] = nil
	lastSettingsSave[player] = nil
	lastSettingsPersist[player] = nil
	lastSummonRequest[player] = nil
	lastRoleAssign[player] = nil
	paidRandomRestrictedCache[player] = nil
	lastProfileResync[player] = nil
	SentProfiles[player] = nil
	ActiveProfiles[player] = nil
	persistentPlayers[player] = nil
	releasedPlayers[player] = nil
end)

-- Autosave with jitter so six players do not all write on the same tick; refreshes the lock time.
task.spawn(function()
	while true do
		task.wait(AUTOSAVE_SECONDS + math.random() * 15)
		for player in persistentPlayers do
			if not releasedPlayers[player] and ActiveProfiles[player] then
				task.spawn(DataManager.SaveProfile, player)
				task.wait(1)
			end
		end
	end
end)

-- PlayerRemoving usually starts each release first, so wait on every in-flight save, not only the
-- ones started here, or the server can close before the lock is released.
game:BindToClose(function()
	for player, profile in ActiveProfiles do
		if persistentPlayers[player] and not releasedPlayers[player] then
			OfflineRewardService.RecordLogout(player, profile)
			RewardsService.ResetPlaytime(profile)
			task.spawn(releaseProfile, player)
		end
	end
	local deadline = os.clock() + 25
	repeat task.wait(0.1) until savesInFlight == 0 or os.clock() > deadline
end)

_G.DataManager = DataManager
