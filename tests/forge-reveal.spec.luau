--!strict
-- ForgeRevealRules (Open Forge roll/reveal by tier, weapon type and variant) and the weapon star layers.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ForgeRevealRules = require(ReplicatedStorage.Shared.Util.ForgeRevealRules)
local WeaponVfxConfig = require(ReplicatedStorage.Shared.Config.WeaponVfxConfig)
local ArtifactCatalog = require(ReplicatedStorage.Shared.Config.ArtifactCatalog)

local function check(cond: any, label: string)
	if not cond then
		error("[FAIL] forge-reveal: " .. label)
	end
end

local function near(a: number, b: number): boolean
	return math.abs(a - b) < 1e-6
end

-- Grades and monotonic scaling.
check(ForgeRevealRules.Grade(1) == "COMMON" and ForgeRevealRules.Grade(5) == "LEGENDARY" and ForgeRevealRules.Grade(7) == "MYTHIC", "grade names")
check(ForgeRevealRules.Grade(12) == "MYTHIC", "past Mythical rolls as Mythical")
check(ForgeRevealRules.Grade(0 / 0) == "COMMON" and ForgeRevealRules.Grade(-3) == "COMMON", "bad tiers clamp to Common")
local prev = ForgeRevealRules.Profile(1, "BOW")
for tier = 2, 7 do
	local p = ForgeRevealRules.Profile(tier, "BOW")
	check(p.SlotSeconds >= prev.SlotSeconds, "manual roll time never drops with tier " .. tier)
	check(p.AutoSlotSeconds >= prev.AutoSlotSeconds, "auto roll time never drops with tier " .. tier)
	check(p.Burst > prev.Burst, "burst grows with tier " .. tier)
	check(p.RingDiameter > prev.RingDiameter, "ring grows with tier " .. tier)
	check(p.AutoSlotSeconds <= p.SlotSeconds, "auto is never slower than manual")
	prev = p
end

-- Legendary+ flags.
do
	local rare = ForgeRevealRules.Profile(3, "AXE")
	check(not rare.Crack and not rare.Pillar and rare.IdleAura == 0, "Rare has no Legendary+ effects")
	local legendary = ForgeRevealRules.Profile(5, "AXE")
	check(legendary.Crack and legendary.Pillar and legendary.Embers and legendary.IdleAura > 0, "Legendary cracks, pillars and keeps an aura")
	check(not legendary.GodRays and not legendary.Lightning, "Legendary has no Exalted/Mythic extras")
	local exalted = ForgeRevealRules.Profile(6, "AXE")
	check(exalted.GodRays and exalted.Crown and not exalted.Lightning, "Exalted adds rays and crown")
	local mythic = ForgeRevealRules.Profile(7, "AXE")
	check(mythic.Lightning and mythic.RiftFlash and mythic.Shards, "Mythical adds lightning, rift and shards")
	check(mythic.Shake > exalted.Shake and exalted.Shake > legendary.Shake and rare.Shake == 0, "shake scales")
end

-- Variants: Enhanced gets a rune ring, Gildforged gold filigree.
do
	local std = ForgeRevealRules.Profile(3, "STAFF", "Standard", false)
	local enh = ForgeRevealRules.Profile(3, "STAFF", nil, true)
	local gild = ForgeRevealRules.Profile(3, "STAFF", "Gildforged", false)
	check(std.Variant == "Standard" and not std.RunicSheen and not std.Filigree, "Standard has no variant fx")
	check(enh.Variant == "Enhanced" and enh.RunicSheen and enh.Rings == std.Rings + 1 and enh.Burst > std.Burst, "Enhanced adds a rune ring")
	check(gild.Variant == "Gildforged" and gild.Filigree and gild.Pillar and gild.Burst > enh.Burst, "Gildforged adds filigree and a pillar")
end

-- A distinct reveal motion per weapon type, each landing at rest.
do
	local seen: { [string]: boolean } = {}
	for _, wt in ArtifactCatalog.ArchetypeTypes do
		local motion = ForgeRevealRules.MotionFor(wt)
		check(not seen[motion], "motion for " .. wt .. " is unique")
		seen[motion] = true
		local rest = ForgeRevealRules.MotionPose(motion, 1)
		check(near(rest.Y, 0) and near(rest.Tilt, 0) and near(rest.Scale, 1), motion .. " ends at rest")
		check(math.abs(rest.Spin) < 1e-6, motion .. " ends with no extra spin")
		local impact = ForgeRevealRules.ImpactAt(motion)
		check(impact > 0 and impact < 1, motion .. " impact inside the reveal")
		for step = 0, 20 do
			local pose = ForgeRevealRules.MotionPose(motion, step / 20)
			check(pose.Scale > 0, motion .. " never scales to zero")
		end
	end
	check(ForgeRevealRules.MotionFor("NOPE") == "LEVITATE", "unknown type levitates")
	local slam = ForgeRevealRules.MotionPose("SLAM", ForgeRevealRules.ImpactAt("SLAM"))
	check(near(slam.Y, 0), "the axe is on the pedestal at its impact")
end

-- Colour climb: upgrade-only, ends on the rolled tier, never above it.
for tier = 1, 7 do
	local last = 0
	for step = 0, 20 do
		local c = ForgeRevealRules.ClimbTier(tier, step / 20)
		check(c >= last, "climb never drops (tier " .. tier .. ")")
		check(c >= 1 and c <= tier, "climb stays within 1..tier")
		last = c
	end
	check(ForgeRevealRules.ClimbTier(tier, 1) == tier, "climb ends on the rolled tier " .. tier)
	check(ForgeRevealRules.ClimbTier(tier, 0.85) == tier, "the last stretch holds the final colour " .. tier)
end
check(ForgeRevealRules.ClimbTier(5, 0 / 0) == 1, "NaN progress starts at the bottom")

-- Schedule: server and client agree; prompts unlock as each pedestal lands.
do
	local durations = ForgeRevealRules.SlotDurations({ 1, 7, 3 }, false)
	check(#durations == 3, "one duration per pedestal")
	check(durations[2] > durations[1], "the Mythical pedestal rolls longer")
	local starts, ends, total = ForgeRevealRules.Schedule(durations, false)
	check(starts[1] == 0 and near(starts[2], ends[1]) and near(starts[3], ends[2]), "slots run back to back")
	check(near(total, ends[3] + ForgeRevealRules.MANUAL_SETTLE_SECONDS), "total includes the settle")
	local autoDur = ForgeRevealRules.SlotDurations({ 1, 7, 3 }, true)
	local _, _, autoTotal = ForgeRevealRules.Schedule(autoDur, true)
	check(autoTotal < total, "auto-roll is faster")
	local decoded = ForgeRevealRules.Decode(ForgeRevealRules.Encode(durations))
	check(#decoded == 3, "encode/decode round trip")
	for i = 1, 3 do
		check(math.abs(decoded[i] - durations[i]) < 0.006, "round trip value " .. i)
	end
	check(#ForgeRevealRules.Decode("0.4,abc") == 0, "garbage schedule rejected")
	check(#ForgeRevealRules.Decode("0.4,99") == 0, "absurd duration rejected")
	check(#ForgeRevealRules.Decode(nil) == 0, "missing schedule is empty")
	check(#ForgeRevealRules.Decode("0.1,0.1,0.1,0.1,0.1,0.1,0.1,0.1") == ForgeRevealRules.MAX_SLOTS, "capped at six pedestals")
	local _, _, emptyTotal = ForgeRevealRules.Schedule({}, false)
	check(emptyTotal == ForgeRevealRules.MANUAL_SETTLE_SECONDS, "empty batch is just the settle")
end

-- Weapon star layers (summon-ceremony-plan PR 5).
do
	local one = WeaponVfxConfig.GetStarLayer(1)
	check(not one.Runes and not one.Inlay and not one.Motes and not one.Awakened, "1★ adds nothing")
	check(WeaponVfxConfig.GetStarLayer(2).Runes and not WeaponVfxConfig.GetStarLayer(3).Inlay, "2-3★ runes only")
	local four = WeaponVfxConfig.GetStarLayer(4)
	check(four.Inlay and four.SecondTrail and not four.Motes, "4★ inlay and second trail")
	check(WeaponVfxConfig.GetStarLayer(6).Motes and not WeaponVfxConfig.GetStarLayer(6).Awakened, "6★ motes")
	check(WeaponVfxConfig.GetStarLayer(7).Awakened, "7★ awakened")
	check(WeaponVfxConfig.GetStarLayer(99).Awakened and not WeaponVfxConfig.GetStarLayer(0 / 0).Runes, "stars clamp")
	local gild = WeaponVfxConfig.GetStarLayer(7, true)
	check(gild.Runes and gild.Inlay and not gild.SecondTrail and not gild.Motes and not gild.Awakened, "Gildforged gets only runes and inlay")

	for tier = 1, 7 do
		local base = WeaponVfxConfig.GetProfile(nil, tier, 1)
		local promoted = WeaponVfxConfig.GetProfile(nil, tier, 7)
		check(promoted.Band == base.Band, "stars never change the rarity band " .. tier)
		check(promoted.BudgetBand - base.BudgetBand <= 1, "star budget bonus capped at +1 band " .. tier)
		check(promoted.BudgetBand <= 5, "star budget never reaches the Gildforged band " .. tier)
		check(promoted.MoteRate >= base.MoteRate, "promotion never lowers the budget " .. tier)
	end
	check(WeaponVfxConfig.GetProfile(nil, 3, 3).BudgetBand == WeaponVfxConfig.GetProfile(nil, 3, 1).BudgetBand, "below 4★ no budget bonus")
	local unstarred = WeaponVfxConfig.GetProfile(nil, 4)
	check(unstarred.Stars == 1 and not unstarred.Layers.Runes, "missing stars means 1★")
end

-- Weapon signatures: every launch tier has its own look; Enhanced adds the enchantment; Gildforged keeps its own.
do
	local seenNames: { [string]: boolean } = {}
	for tier = 1, 7 do
		local sigs = WeaponVfxConfig.GetSignatures(tier, false, false)
		check(#sigs == 1, "one signature for tier " .. tier)
		local emitters = sigs[1].Emitters
		check(#emitters >= 1, "tier " .. tier .. " has emitters")
		local key = ""
		for _, spec in emitters do
			check(spec.Rate > 0 and spec.Rate <= 12, spec.Name .. " rate within budget")
			check(spec.Lifetime[1] <= spec.Lifetime[2], spec.Name .. " lifetime range")
			check(string.sub(spec.Name, 1, 4) == "Vfx_", spec.Name .. " is cleared on re-apply (Vfx_ prefix)")
			key ..= spec.Name
		end
		check(not seenNames[key], "tier " .. tier .. " looks different from the tiers below")
		seenNames[key] = true
	end
	check(WeaponVfxConfig.GetSignatures(12, false, false)[1] == WeaponVfxConfig.TierSignatures[7], "past Mythical uses Mythical's")
	local enhanced = WeaponVfxConfig.GetSignatures(3, true, false)
	check(#enhanced == 2 and enhanced[2] == WeaponVfxConfig.EnhancedSignature, "Enhanced adds the enchantment")
	check(#WeaponVfxConfig.GetSignatures(8, true, true) == 0, "Gildforged keeps its bespoke look")
end

-- Forge roll entrance scene: Exalted+ on the owner's pedestal, unless turned off or Reduce Motion is on.
do
	check(not ForgeRevealRules.WantsCinematic(4, true, false, true), "Superior gets no entrance")
	check(ForgeRevealRules.WantsCinematic(5, true, false, true), "Exalted gets an entrance")
	check(ForgeRevealRules.WantsCinematic(7, nil, nil, true), "on by default")
	check(ForgeRevealRules.WantsCinematic(12, true, false, true), "past Mythical still plays")
	check(not ForgeRevealRules.WantsCinematic(6, false, false, true), "the Overview toggle turns it off")
	check(not ForgeRevealRules.WantsCinematic(6, true, true, true), "Reduce Motion skips it")
	check(not ForgeRevealRules.WantsCinematic(6, true, false, false), "never for another Master's pedestal")
	-- Arrivals mirror the hero summon: Exalted a glimpse, Legendary+ the full emergence.
	check(ForgeRevealRules.CinematicArrival(4) == nil, "no arrival below Exalted")
	check(ForgeRevealRules.CinematicArrival(5) == "GLIMPSE", "Exalted glimpses")
	check(ForgeRevealRules.CinematicArrival(6) == "FULL" and ForgeRevealRules.CinematicArrival(9) == "FULL", "Legendary+ gets the full arrival")
	check(ForgeRevealRules.ArrivalTimings.GLIMPSE.Emerge == 0, "a glimpse does not emerge")
	check(ForgeRevealRules.ArrivalTimings.FULL.Emerge > 0, "a full arrival emerges from the rift")
	check(ForgeRevealRules.CinematicSeconds(4) == 0, "no length below Exalted")
	check(ForgeRevealRules.CinematicSeconds(5) > 0, "Exalted has a length")
	check(ForgeRevealRules.CinematicSeconds(6) > ForgeRevealRules.CinematicSeconds(5), "Legendary holds longer")
	check(ForgeRevealRules.CinematicSeconds(7) > ForgeRevealRules.CinematicSeconds(6), "Mythical holds longest")
	check(ForgeRevealRules.CinematicSeconds(7) <= 7.5, "no longer than a hero's full arrival")
	-- Every weapon type strikes its own pose.
	local seen = {}
	for _, weaponType in { "SWORD_SHIELD", "DAGGERS", "BOW", "AXE", "STAFF", "TOME" } do
		local pose = ForgeRevealRules.PoseFor(weaponType)
		check(not seen[pose], weaponType .. " has its own pose")
		seen[pose] = true
	end
	check(ForgeRevealRules.PoseFor(nil) == "RAISED", "unknown types float upright")
end

print("[PASS] forge-reveal")
