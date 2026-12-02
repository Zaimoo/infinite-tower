--!strict
-- ReplicatedStorage/Shared/Util/AutoSynthRules.luau
-- Economy Step 11 (E3), docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md §14 and GDD §4.4. With the player key
-- AutoSynthFodder on, a hero summon that would go past the hero cap is not refused: the new Common and Uncommon heroes
-- past the cap are fed to The Pit for free, into the hero the Master marked there (profile.AutoSynthTarget). Rare or
-- better heroes are always kept. Pure rules shared by DataManager, PitService, the Pit UI and the specs.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HeroCatalog = require(ReplicatedStorage.Shared.Config.HeroCatalog)
local Stats = require(ReplicatedStorage.Shared.Util.StatFormulas)

local AutoSynthRules = {}

AutoSynthRules.MAX_FODDER_TIER = 2 -- Common and Uncommon

-- Whether a freshly summoned hero may be fed automatically: Common or Uncommon, from a normal banner, not a mirror.
function AutoSynthRules.IsFodder(hero: any): boolean
	if type(hero) ~= "table" or Stats.IsMirror(hero) then return false end
	local seed = HeroCatalog.Seeds[hero.TemplateId]
	if not seed or seed.BannerOrigin == "WORLD_BOSS" then return false end
	return (hero.Rarity or HeroCatalog.RarityOf(hero.TemplateId) or 99) <= AutoSynthRules.MAX_FODDER_TIER
end

-- Why `uuid` can't take auto-fed EXP right now, or nil when it can. `now` defaults to os.time().
function AutoSynthRules.TargetProblem(profile: any, uuid: any, now: number?): string?
	if type(uuid) ~= "string" or uuid == "" then return "Mark a hero for auto-feed in The Pit." end
	local hero = profile and profile.Heroes and profile.Heroes[uuid]
	if type(hero) ~= "table" then return "The auto-feed hero is no longer in your roster." end
	if Stats.IsMirror(hero) then return "Mirror heroes don't level." end
	if (hero.ComaUntilTimestamp or 0) > (now or os.time()) or hero.IsHardAuditComa then return "The auto-feed hero is recovering from Coma." end
	if (hero.Level or 1) >= Stats.GetMaxLevel(hero.Stars or 1) then return "The auto-feed hero is at its level cap. Promote it or mark another." end
	return nil
end

-- Up to `count` fodder heroes from `heroes` (this summon's results), weakest first: lowest rarity, then the order they
-- were summoned in.
function AutoSynthRules.PickFodder(heroes: { any }, count: number): { any }
	local fodder = {}
	for index, hero in heroes do
		if AutoSynthRules.IsFodder(hero) then table.insert(fodder, { Hero = hero, Index = index }) end
	end
	table.sort(fodder, function(a, b)
		local ra, rb = a.Hero.Rarity or 1, b.Hero.Rarity or 1
		if ra ~= rb then return ra < rb end
		return a.Index < b.Index
	end)
	local picked = {}
	for i = 1, math.min(math.max(0, math.floor(count)), #fodder) do
		table.insert(picked, fodder[i].Hero)
	end
	return picked
end

-- Whether a summon of `count` heroes may go ahead past the cap with auto-feed: only while the roster is not already
-- over the cap (Rare+ heroes from an auto-fed summon may overflow it, and the next summon is then refused as usual).
function AutoSynthRules.AllowsOverCap(heroCount: number, heroCap: number): boolean
	return heroCount <= heroCap
end

-- Lazy repair (every load and sync): a marked hero that is gone, or a non-string mark, is cleared.
function AutoSynthRules.Sanitize(profile: any)
	local uuid = profile.AutoSynthTarget
	if uuid ~= nil and (type(uuid) ~= "string" or type(profile.Heroes) ~= "table" or profile.Heroes[uuid] == nil) then
		profile.AutoSynthTarget = nil
	end
end

return table.freeze(AutoSynthRules)
