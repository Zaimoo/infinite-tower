--!strict
-- CeremonyRules (Ceremony setting: Full / New only / Quick), the settings schema, and the D2 label rule.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CeremonyRules = require(ReplicatedStorage.Shared.Util.CeremonyRules)
local SettingsConfig = require(ReplicatedStorage.Shared.Config.SettingsConfig)
local SummonCutsceneRules = require(ReplicatedStorage.Shared.Util.SummonCutsceneRules)
local PitRitualRules = require(ReplicatedStorage.Shared.Util.PitRitualRules)
local HeroCatalog = require(ReplicatedStorage.Shared.Config.HeroCatalog)

local function check(cond: any, label: string)
	if not cond then
		error("[FAIL] ceremony-rules: " .. label)
	end
end

-- Levels
check(CeremonyRules.NormalizeLevel("FULL") == "FULL", "FULL kept")
check(CeremonyRules.NormalizeLevel("bogus") == "NEW", "unknown level falls back to NEW")
check(CeremonyRules.NormalizeLevel(nil) == "NEW", "nil falls back to NEW")
check(CeremonyRules.NextLevel("NEW") == "FULL" and CeremonyRules.NextLevel("FULL") == "QUICK" and CeremonyRules.NextLevel("QUICK") == "NEW", "chip cycles NEW > FULL > QUICK")

-- D6: tower fights, bounties and duels force Quick.
check(not CeremonyRules.ContextForcesQuick(nil), "no context, no force")
check(not CeremonyRules.ContextForcesQuick({}), "empty context, no force")
check(CeremonyRules.ContextForcesQuick({ InEncounter = true }), "encounter forces")
check(CeremonyRules.ContextForcesQuick({ CarryingBounty = true }), "bounty forces")
check(CeremonyRules.ContextForcesQuick({ InDuel = true }), "duel forces")

-- Arrivals under each level; Quick and forced keep a Watch arrival for anything that had a cinematic.
do
	local a, w = CeremonyRules.ApplyLevel("FULL", "FULL", false)
	check(a == "FULL" and not w, "Full keeps FULL")
	a, w = CeremonyRules.ApplyLevel("POSE", "NEW", false)
	check(a == "CARD", "New only drops the repeat POSE")
	a, w = CeremonyRules.ApplyLevel("GLIMPSE", "NEW", false)
	check(a == "GLIMPSE", "New only keeps first-discovery GLIMPSE")
	a, w = CeremonyRules.ApplyLevel("FULL", "QUICK", false)
	check(a == "CARD" and w == true, "Quick turns FULL into a card with Watch arrival")
	a, w = CeremonyRules.ApplyLevel("GLIMPSE", "FULL", true)
	check(a == "CARD" and w == true, "forced context cards everything, Watch kept")
	a, w = CeremonyRules.ApplyLevel("CARD", "FULL", true)
	check(a == "CARD" and not w, "a plain card has no Watch")
	-- Legendary+ heroes keep their arrival at every level; only a forced context cards them.
	a, w = CeremonyRules.ApplyLevel("POSE", "NEW", false, 5)
	check(a == "POSE" and not w, "New only keeps a repeat Legendary POSE")
	a, w = CeremonyRules.ApplyLevel("POSE", "NEW", false, 6)
	check(a == "POSE" and not w, "New only keeps a repeat Exalted POSE")
	a, w = CeremonyRules.ApplyLevel("FULL", "QUICK", false, 6)
	check(a == "FULL" and not w, "Quick keeps a new Exalted FULL")
	a, w = CeremonyRules.ApplyLevel("GLIMPSE", "QUICK", false, 4)
	check(a == "CARD" and w == true, "Quick still cards a Superior GLIMPSE")
	a, w = CeremonyRules.ApplyLevel("POSE", "FULL", true, 7)
	check(a == "CARD" and w == true, "forced context still cards a Mythical")
	a, w = CeremonyRules.ApplyLevel("CARD", "QUICK", false, 7)
	check(a == "CARD" and not w, "a card stays a card")
end

-- Pit
check(CeremonyRules.ResolvePit("FULL", "SYNTHESIS", false, false) == true, "Full plays every synthesis")
check(CeremonyRules.ResolvePit("NEW", "SYNTHESIS", false, false) == false, "New only skips a synthesis with no level-up")
check(CeremonyRules.ResolvePit("NEW", "SYNTHESIS", true, false) == true, "New only plays a level-up synthesis")
check(CeremonyRules.ResolvePit("NEW", "PROMOTION", false, false) == true, "New only plays promotions")
check(CeremonyRules.ResolvePit("QUICK", "PROMOTION", true, false) == false, "Quick skips the ritual")
check(CeremonyRules.ResolvePit("FULL", "PROMOTION", true, true) == false, "forced context skips the ritual")

-- Forge promotion ceremony
check(CeremonyRules.ResolveForge("NEW", 1, 2, false) == "HAMMER", "ordinary step hammers")
check(CeremonyRules.ResolveForge("FULL", 3, 4, false) == "QUENCH", "reaching 4★ quenches")
check(CeremonyRules.ResolveForge("FULL", 2, 5, true) == "QUENCH", "a batch that crosses 4★ quenches")
check(CeremonyRules.ResolveForge("NEW", 6, 7, false) == "AWAKEN", "reaching 7★ awakens")
check(CeremonyRules.ResolveForge("NEW", 4, 5, false) == "HAMMER", "past 4★ hammers")
check(CeremonyRules.ResolveForge("QUICK", 6, 7, false) == "PANEL", "Quick single is the panel")
check(CeremonyRules.ResolveForge("QUICK", 1, 5, true) == "LINE", "Quick batch is one line")

-- Skip streak hint
do
	local streak, offer = 0, false
	for _ = 1, CeremonyRules.SKIP_STREAK_HINT - 1 do
		streak, offer = CeremonyRules.NoteSkip(streak, true, "NEW", false)
		check(not offer, "no hint before the streak")
	end
	streak, offer = CeremonyRules.NoteSkip(streak, true, "NEW", false)
	check(offer, "hint offered at the streak")
	local _, offerShown = CeremonyRules.NoteSkip(streak, true, "NEW", true)
	check(not offerShown, "hint is offered only once")
	local _, offerQuick = CeremonyRules.NoteSkip(99, true, "QUICK", false)
	check(not offerQuick, "no hint when already Quick")
	local reset = CeremonyRules.NoteSkip(streak, false, "NEW", false)
	check(reset == 0, "watching resets the streak")
end

-- Settings schema
do
	local s = SettingsConfig.Sanitize({ CeremonySummons = "FULL", CeremonyPit = "nope", CeremonyForge = 3, CeremonyHintShown = "yes" })
	check(s.CeremonySummons == "FULL", "valid ceremony level kept")
	check(s.CeremonyPit == "NEW", "invalid ceremony level defaults to New only")
	check(s.CeremonyForge == "NEW", "non-string ceremony level defaults")
	check(s.CeremonyHintShown == false, "non-boolean hint flag defaults")
	for _, key in SettingsConfig.CEREMONY_KEYS do
		check(SettingsConfig.DEFAULTS[key] == "NEW", key .. " defaults to New only")
	end
end

-- D2 labels: every arrival label is a hero rarity name; Pit star words never reuse one.
do
	local rarityNames: { [string]: boolean } = {}
	for _, name in HeroCatalog.RarityNames do
		rarityNames[string.upper(name)] = true
	end
	for r = 1, #HeroCatalog.RarityNames do
		check(SummonCutsceneRules.RarityLabel(r) == string.upper(HeroCatalog.RarityName(r)), "arrival label " .. r .. " is the rarity name")
	end
	for stars = 2, 7 do
		local word = PitRitualRules.STAR_RANK_WORDS[stars]
		check(type(word) == "string" and word ~= "", "star word for " .. stars)
		check(not rarityNames[word], "star word " .. word .. " is not a rarity name")
		local theme = PitRitualRules.ResolvePromotionTheme(stars)
		check(string.find(theme.Badge, word, 1, true) == 1, "promotion badge for " .. stars .. " uses its star word")
	end
end

print("[PASS] ceremony-rules")
