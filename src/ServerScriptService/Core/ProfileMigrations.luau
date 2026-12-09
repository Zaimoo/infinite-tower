--!strict
-- ServerScriptService/Core/ProfileMigrations.luau
-- Lazy save migrations run by DataManager when a profile loads. Never assume an old profile has the
-- new shape: every field is created or derived here before gameplay code reads it.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HeroCatalog = require(ReplicatedStorage.Shared.Config.HeroCatalog)
local FortressTree = require(ReplicatedStorage.Shared.Util.FortressTree)
local Onboarding = require(ReplicatedStorage.Shared.Util.Onboarding)
local RewardRules = require(ReplicatedStorage.Shared.Util.RewardRules)
local SettingsConfig = require(ReplicatedStorage.Shared.Config.SettingsConfig)
local NotorietyRules = require(ReplicatedStorage.Shared.Util.NotorietyRules)
local PotionRules = require(ReplicatedStorage.Shared.Util.PotionRules)
local BattlePassRules = require(ReplicatedStorage.Shared.Util.BattlePassRules)
local ForgeRollRules = require(ReplicatedStorage.Shared.Util.ForgeRollRules)
local RestedXpRules = require(ReplicatedStorage.Shared.Util.RestedXpRules)
local BannerFairness = require(ReplicatedStorage.Shared.Util.BannerFairness)
local DiscoveryRules = require(ReplicatedStorage.Shared.Util.DiscoveryRules)

local ProfileMigrations = {}

ProfileMigrations.CurrentSchema = 19

-- Rarity a template had when these old saves were written, where it differs from today's catalog.
-- Han was the Common starter before he became Mythical; Valeria was Superior before moving to Legendary.
local LEGACY_RARITY: { [string]: number } = { hero_han = 1, hero_valeria = 4 }

local function legacyRarity(templateId: string?): number
	return (templateId and LEGACY_RARITY[templateId]) or HeroCatalog.RarityOf(templateId)
end

local function blankFacility(level: number): any
	return {
		Level = level,
		AssignedHeroUUIDs = {},
	}
end
ProfileMigrations.BlankFacility = blankFacility

-- v3 (Phase 4): onboarding and unlocks, Fortress Tree from bought facility levels, God's Blessing,
-- and the inherent rarity of every owned hero. Stars and levels are untouched.
function ProfileMigrations.ToV3(profile: any)
	if (profile.SchemaVersion or 1) >= 3 then return end
	Onboarding.MigrateUnlocks(profile)
	profile.Facilities = profile.Facilities or {}
	-- Saves from before squad slots were locked keep every slot a hero already stands in.
	local highestSlot = 1
	for _, hero in pairs(profile.Heroes or {}) do
		local slot = tonumber(string.match(hero.Assignment or "", "^SQUAD_SLOT_(%d+)$"))
		if slot then highestSlot = math.max(highestSlot, slot) end
	end
	profile.FortressTree = FortressTree.NodesFromFacilityLevels(profile.Facilities, highestSlot)
	profile.Facilities.GodsBlessing = profile.Facilities.GodsBlessing or blankFacility(0)
	for _, hero in pairs(profile.Heroes or {}) do
		hero.Rarity = legacyRarity(hero.TemplateId)
	end
	profile.SchemaVersion = 3
end

-- v4: every hero is summoned at 1★ and its rarity carries the power its old summon star gave. Owned heroes drop
-- the stars they got for free at summon (Rarity - 1) and keep any promotions bought on top. Levels above the new
-- cap (Stars x 10) are clamped, and the XP toward the next level is cleared.
function ProfileMigrations.ToV4(profile: any)
	if (profile.SchemaVersion or 1) >= 4 then return end
	for _, hero in pairs(profile.Heroes or {}) do
		local rarity = hero.Rarity or legacyRarity(hero.TemplateId)
		hero.Rarity = rarity
		local stars = if type(hero.Stars) == "number" then math.floor(hero.Stars) else 1
		hero.Stars = math.max(1, stars - (rarity - 1))
		local cap = hero.Stars * 10
		if type(hero.Level) ~= "number" or hero.Level > cap then
			hero.Level = math.min(type(hero.Level) == "number" and hero.Level or 1, cap)
			hero.XP = 0
		end
	end
	profile.SchemaVersion = 4
end

-- v5: levels are per star (Lv 1-10 each), promotion resets to Lv 1. Convert the old absolute level to the level
-- within the current star; a level below this star's floor becomes Lv 1 (stats only rise), above 10 becomes Lv 10.
function ProfileMigrations.ToV5(profile: any)
	if (profile.SchemaVersion or 1) >= 5 then return end
	for _, hero in pairs(profile.Heroes or {}) do
		local stars = if type(hero.Stars) == "number" then math.max(1, math.floor(hero.Stars)) else 1
		local old = if type(hero.Level) == "number" then math.floor(hero.Level) else 1
		local level = math.clamp(old - (stars - 1) * 10, 1, 10)
		if level ~= old - (stars - 1) * 10 then hero.XP = 0 end
		hero.Level = level
	end
	profile.SchemaVersion = 5
end

-- Facility fields from removed systems: the manual claim chest and the plot rune espionage (Bless / Leech / Purge).
local LEGACY_FACILITY_FIELDS = { "UncollectedOutput", "BlessedUntil", "LeechedUntil", "LeechVisitorUserId", "LastRuneTimestamp", "LastRuneWasLeech" }

-- What an Imprint Catalyst cost to craft, refunded for any still held when imprints were removed.
local CATALYST_REFUND = { Gold = 150, Gems = 15, SoulEssence = 4 }

-- v7: drop the removed social systems (pacts, mercenaries, mimic chests, rune espionage) and their facility fields,
-- the removed Pit imprints (hero memories, imprint slots, Imprint Catalysts, refunded at their crafting cost) and the
-- display-only passive trait name each hero carried.
function ProfileMigrations.ToV7(profile: any)
	if (profile.SchemaVersion or 1) >= 7 then return end
	profile.Social = nil
	for _, facility in pairs(profile.Facilities or {}) do
		if type(facility) == "table" then
			for _, key in ipairs(LEGACY_FACILITY_FIELDS) do facility[key] = nil end
		end
	end
	for _, hero in pairs(profile.Heroes or {}) do
		hero.InheritedImprints = nil
		hero.PassiveTrait = nil
		hero.ImprintCapacity = nil
		if type(hero.SynthesisHistory) == "table" then hero.SynthesisHistory.ImprintsPerformed = nil end
	end
	local materials = profile.PitMaterials
	if type(materials) == "table" then
		local catalysts = materials.ImprintCatalyst
		if type(catalysts) == "number" and catalysts == catalysts and catalysts > 0 and catalysts < math.huge then
			catalysts = math.floor(catalysts)
			profile.Currencies = profile.Currencies or {}
			profile.Currencies.Gold = (profile.Currencies.Gold or 0) + catalysts * CATALYST_REFUND.Gold
			profile.Currencies.Gems = (profile.Currencies.Gems or 0) + catalysts * CATALYST_REFUND.Gems
			materials.SoulEssence = (tonumber(materials.SoulEssence) or 0) + catalysts * CATALYST_REFUND.SoulEssence
		end
		materials.ImprintCatalyst = nil
	end
	profile.SchemaVersion = 7
end

-- v8: free rewards (GDD §4.8). Older saves start with nothing claimed, so their first daily reward,
-- weekly chest and every promo code are available.
function ProfileMigrations.ToV8(profile: any)
	if (profile.SchemaVersion or 1) >= 8 then return end
	RewardRules.EnsureState(profile)
	profile.SchemaVersion = 8
end

-- What one Promotion Stone cost in Soul Essence before Soul Essence was removed.
local ESSENCE_PER_STONE = 8

-- v9: Soul Essence is gone (no Conversion, no crafting). Held essence becomes Promotion Stones at the old
-- crafting rate, free of the Gold and Gems the recipe also charged, rounded up so no one loses a partial stone.
function ProfileMigrations.ToV9(profile: any)
	if (profile.SchemaVersion or 1) >= 9 then return end
	local materials = profile.PitMaterials
	if type(materials) == "table" then
		local essence = materials.SoulEssence
		if type(essence) == "number" and essence == essence and essence > 0 and essence < math.huge then
			local stones = tonumber(materials.PromotionStone) or 0
			materials.PromotionStone = stones + math.ceil(math.floor(essence) / ESSENCE_PER_STONE)
		end
		materials.SoulEssence = nil
	end
	profile.SchemaVersion = 9
end

-- v10: reputation (plan B6, GDD §6.1). Every older save starts with no thefts, bounties or escapes.
function ProfileMigrations.ToV10(profile: any)
	if (profile.SchemaVersion or 1) >= 10 then return end
	profile.Notoriety = NotorietyRules.Ensure(profile.Notoriety)
	profile.SchemaVersion = 10
end

-- v11: Battle Pass and potions (GDD §4.9). Older saves start the current season at level 0 with no
-- potions and no running boosts.
function ProfileMigrations.ToV11(profile: any)
	if (profile.SchemaVersion or 1) >= 11 then return end
	PotionRules.EnsureState(profile)
	BattlePassRules.EnsureState(profile, os.time())
	profile.SchemaVersion = 11
end

-- v12: Open Forge pedestal rolling state (Slots + Auto-Roll filter) and uncapped RollLuckRank.
function ProfileMigrations.ToV12(profile: any)
	if (profile.SchemaVersion or 1) >= 12 then return end
	ForgeRollRules.EnsureState(profile)
	if type(profile.FortressTree) ~= "table" or type(profile.FortressTree.Nodes) ~= "table" then
		profile.FortressTree = FortressTree.DefaultTree()
	end
	profile.FortressTree.RollLuckRank = FortressTree.RollLuckRank(profile.FortressTree)
	profile.SchemaVersion = 12
end

-- v13 (economy Step 8): the Rested XP pool, empty and dated today.
function ProfileMigrations.ToV13(profile: any)
	if (profile.SchemaVersion or 1) >= 13 then return end
	RestedXpRules.EnsureState(profile, os.time())
	profile.SchemaVersion = 13
end

-- v14 (economy Step 10): Call of the Rift's Wishlist Spark, no pulls banked and Han as the wishlist hero.
function ProfileMigrations.ToV14(profile: any)
	if (profile.SchemaVersion or 1) >= 14 then return end
	BannerFairness.EnsureWishlist(profile)
	profile.SchemaVersion = 14
end

-- v15 (economy Step 12): the New Master track's progress, profile.Rewards.NewMaster (no days claimed).
function ProfileMigrations.ToV15(profile: any)
	if (profile.SchemaVersion or 1) >= 15 then return end
	RewardRules.EnsureState(profile)
	profile.SchemaVersion = 15
end

-- v16 (economy Step 13): the Battle Pass gains ChestXp (PassV3 Bonus Chests) and the day's combat XP for the soft cap,
-- all at 0.
function ProfileMigrations.ToV16(profile: any)
	if (profile.SchemaVersion or 1) >= 16 then return end
	BattlePassRules.EnsureState(profile, os.time())
	profile.SchemaVersion = 16
end

-- v17 (GDD §4.8.1): the last update alert this Master saw. Empty, so returning players get the live one once.
function ProfileMigrations.ToV17(profile: any)
	if (profile.SchemaVersion or 1) >= 17 then return end
	if type(profile.LastSeenUpdateId) ~= "string" then profile.LastSeenUpdateId = "" end
	profile.SchemaVersion = 17
end

-- v18 (summon ceremony plan, PR 1): the discovery Codex, seeded from everything the Master owns now. Templates fed
-- away before v18 can't be recovered (accepted): they show as NEW once more.
function ProfileMigrations.ToV18(profile: any)
	if (profile.SchemaVersion or 1) >= 18 then return end
	DiscoveryRules.Seed(profile)
	profile.SchemaVersion = 18
end

-- v19 (GDD §4.9): the Battle Pass grew from 30 levels to 50, and the heroes moved from Lv.30 to Lv.50. XP is scaled
-- to the same share of the track (from 1,000 XP levels, or 2,500 under PassV3), and a hero already claimed at Lv.30
-- stays claimed at Lv.50 (BattlePassRules.MigrateToLongTrack).
function ProfileMigrations.ToV19(profile: any)
	if (profile.SchemaVersion or 1) >= 19 then return end
	local state = BattlePassRules.EnsureState(profile, os.time())
	BattlePassRules.MigrateToLongTrack(state, if BattlePassRules.V3() then 2500 else 1000)
	profile.SchemaVersion = 19
end

-- Hero template ids that were renamed: old id -> new id. Saved heroes keep their template id, so
-- every load moves them to the new one (cheap and idempotent, so it isn't tied to a schema
-- version). Rourke became Rook.
ProfileMigrations.RENAMED_TEMPLATES = table.freeze({ hero_rourke = "hero_rook" } :: { [string]: string })

function ProfileMigrations.RenameTemplates(profile: any)
	if type(profile.Heroes) ~= "table" then return end
	for _, hero in profile.Heroes do
		local renamed = type(hero) == "table" and ProfileMigrations.RENAMED_TEMPLATES[hero.TemplateId]
		if renamed then
			hero.TemplateId = renamed
		end
	end
end

function ProfileMigrations.Run(profile: any)
	-- First, so every later step (and gameplay) only sees current template ids.
	ProfileMigrations.RenameTemplates(profile)
	ProfileMigrations.ToV3(profile)
	ProfileMigrations.ToV4(profile)
	ProfileMigrations.ToV5(profile)
	if profile.SchemaVersion < 6 then
		profile.Onboarding = profile.Onboarding or Onboarding.NewState()
		Onboarding.EnsureGuide(profile.Onboarding)
		profile.SchemaVersion = 6
	end
	ProfileMigrations.ToV7(profile)
	ProfileMigrations.ToV8(profile)
	ProfileMigrations.ToV9(profile)
	ProfileMigrations.ToV10(profile)
	ProfileMigrations.ToV11(profile)
	ProfileMigrations.ToV12(profile)
	ProfileMigrations.ToV13(profile)
	ProfileMigrations.ToV14(profile)
	ProfileMigrations.ToV15(profile)
	ProfileMigrations.ToV16(profile)
	ProfileMigrations.ToV17(profile)
	ProfileMigrations.ToV18(profile)
	ProfileMigrations.ToV19(profile)
	DiscoveryRules.EnsureCodex(profile) -- repairs a damaged Codex every load
	ForgeRollRules.EnsureState(profile)
	RestedXpRules.EnsureState(profile, os.time()) -- repairs a damaged pool; new profiles start at the current schema
	BannerFairness.EnsureWishlist(profile) -- likewise for the Wishlist Spark
	profile.Settings = SettingsConfig.Sanitize(profile.Settings)
	-- Robux receipts already granted (ShopService) and cumulative Robux donated/spent. Idempotent.
	if type(profile.PurchaseIds) ~= "table" then profile.PurchaseIds = {} end
	if type(profile.TotalRobuxDonated) ~= "number" then profile.TotalRobuxDonated = 0 end
	if type(profile.LastSeenUpdateId) ~= "string" then profile.LastSeenUpdateId = "" end -- repairs a damaged value
end

return ProfileMigrations
