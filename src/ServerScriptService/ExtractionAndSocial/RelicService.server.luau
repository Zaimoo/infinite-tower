--!strict
-- ServerScriptService/ExtractionAndSocial/RelicService.server.luau
-- Physical Relic Extraction, Overhead Welding, Fumbles & Private Plot Extraction

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local SanctuaryRules = require(Shared.Util.TowerSanctuaryRules)
local RelicConfig = require(Shared:WaitForChild("Config"):WaitForChild("RelicConfig"))
local TowerFloorConfig = require(Shared.Config:WaitForChild("TowerFloorConfig"))
local GildedGrimoire = require(Shared:WaitForChild("Util"):WaitForChild("GildedGrimoire"))
local BillboardThemes = require(Shared.Config:WaitForChild("BillboardThemes"))
local TowerRuns = require(script.Parent.Parent:WaitForChild("Combat"):WaitForChild("TowerRunService"))
local TowerRun = require(Shared.Util.TowerRun)
local LootDuel = require(Shared.Util.LootDuel)

local RemotesFolder = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("RelicPactRemotes")
local RelicStateRemote = RemotesFolder:WaitForChild("RelicStateChanged") :: RemoteEvent

local PhysicalRelicsFolder = Workspace:WaitForChild("PhysicalRelics")
local PlotsFolder = Workspace:WaitForChild("WaitingRoomPlots")

local function getDataManager(): any
	while not _G.DataManager do
		task.wait(0.05)
	end
	return _G.DataManager
end

export type RelicTierId = string

export type ActiveRelic = {
	RelicId: number,
	RewardMultiplier: number, -- Gold multiplier from the floor the relic dropped on
	GemMultiplier: number, -- Gem multiplier from the floor the relic dropped on
	FloorId: number,
	RoomGeneration: number,
	TierId: RelicTierId,
	Part: BasePart,
	BillboardStatus: TextLabel?,
	Weld: WeldConstraint?,
	Carrier: Player?,
	LockedUserId: number?,
	LockExpiresAt: number,
	-- "SPAWN": a fresh drop is sealed for everyone (its killer too) until LockExpiresAt.
	-- "FUMBLE": only LockedUserId may take it back until LockExpiresAt.
	LockKind: string?,
	Prompt: ProximityPrompt?,
	DespawnAt: number,
	PickupBlockedUserId: number?,
	PickupBlockedUntil: number?,
	-- Bounty duels (GDD 6.1): the killer owns the relic; anyone else carrying it is a [Loot Thief].
	KillerUserId: number,
	KillerName: string?,
	OriginalOwnerUserId: number, -- the killer at spawn; a duel win changes KillerUserId, never this
	-- A new Master's first relic (their first Floor 1 clear): nobody else may carry it, so it can't be
	-- stolen, for as long as it exists. Docs: first-session-and-social-plan.md A4.
	ProtectedForUserId: number?,
	-- A Rival Master lesson's relic (A7): only this player may take it, and taking it opens a
	-- private, training bounty (CombatSimulation registerPickup).
	TrainingFor: number?,
	LockedOut: { [number]: boolean }?, -- duel losers, for the relic's lifetime
	DuelLocked: boolean?, -- nobody may pick it up while its duel runs
}

local BASE_WALKSPEED = 16.0
local BASE_JUMPPOWER = 50.0
local FUMBLE_STUN_SECONDS = 1.0
local FUMBLE_OWNER_LOCK_SECONDS = 5.0
local HEART_ARCHON_CHANCE = 0.10 -- Hearts drop from Alphas now, so a free Exalted Archon stays a rare jackpot

local Tower=require(script.Parent.Parent.Core.TowerFloorService)
Tower.Init()
local RelicService = {}
local NextRelicId = 1
local ActiveRelics: { [number]: ActiveRelic } = {}
local CarrierToRelic: { [Player]: ActiveRelic } = {}
local PlayerStunnedUntil: { [Player]: number } = {}

local function getCharacterParts(player: Player): (Humanoid?, BasePart?)
	local char = player.Character
	if not char then
		return nil, nil
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	return hum, hrp
end

function RelicService.StunPlayer(player: Player, durationSec: number)
	local now = os.clock()
	PlayerStunnedUntil[player] = math.max(PlayerStunnedUntil[player] or 0, now + durationSec)
end

local function updateMasterMovementAttributes(player: Player, now: number)
	local hum, hrp = getCharacterParts(player)
	local char = player.Character
	if not hum or not hrp or not char then
		return
	end

	local stunnedUntil = PlayerStunnedUntil[player] or 0
	if now < stunnedUntil then
		if char:GetAttribute("IsRelicStunned") ~= true then
			char:SetAttribute("IsRelicStunned", true)
		end
		if char:GetAttribute("RelicSpeedMultiplier") ~= 0 then
			char:SetAttribute("RelicSpeedMultiplier", 0)
		end
		if hum.WalkSpeed ~= 0 then hum.WalkSpeed = 0 end
		if hum.JumpPower ~= 0 then hum.JumpPower = 0 end
		return
	end
	if char:GetAttribute("IsRelicStunned") == true then
		char:SetAttribute("IsRelicStunned", false)
	end

	local relic = CarrierToRelic[player]
	if not relic then
		local prevMult = char:GetAttribute("RelicSpeedMultiplier")
		if prevMult ~= nil then
			char:SetAttribute("RelicSpeedMultiplier", nil)
			hum.WalkSpeed = BASE_WALKSPEED
			hum.JumpPower = BASE_JUMPPOWER
		end
		return
	end

	local spec = RelicConfig[relic.TierId]
	local penalty = spec.WalkSpeedPenalty

	local multiplier = math.clamp(1.0 - penalty, 0.35, 1.0)
	local targetJump = if spec.DisableJump then 0 else BASE_JUMPPOWER
	if char:GetAttribute("RelicSpeedMultiplier") ~= multiplier then
		char:SetAttribute("RelicSpeedMultiplier", multiplier)
		hum.WalkSpeed = BASE_WALKSPEED * multiplier
	end
	if hum.JumpPower ~= targetJump then
		hum.JumpPower = targetJump
	end
end

function RelicService.SpawnRelic(tierId: RelicTierId, worldPos: Vector3, initialOwnerUserId: number?, protected: boolean?): ActiveRelic
	local spec = RelicConfig[tierId] or RelicConfig.MANA_GEODE
	local context=assert(Tower.ContextAt(worldPos),"Relic spawn outside room")
	local goldMult, gemMult = TowerFloorConfig.RelicFloorMultipliers(context.FloorId)
	local relicId = NextRelicId
	NextRelicId += 1

	-- Invisible authoritative root: pickup range, welds, ground drops and the billboard hang off it.
	-- Each client builds the relic's model and effects around it (RelicVisualController).
	local part = Instance.new("Part")
	part.Name = string.format("Relic_%s_%d", tierId, relicId)
	part.Size = spec.BiomeTier == 4 and Vector3.new(4.2, 4.2, 4.2) or Vector3.new(3.2, 3.8, 3.2)
	part.Position = Vector3.new(worldPos.X, math.max(3.5, worldPos.Y + 2.2), worldPos.Z)
	part.Transparency = 1
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part:SetAttribute("RelicTier", tierId)
	part:SetAttribute("RelicCarried", false)
	part.Parent = PhysicalRelicsFolder

	-- World-space relic label (Doc 4 Section 5.1): no plate, three short lines. The name is in the rarity
	-- colour (Config/BillboardThemes), then what it is worth here, then a status line that stays empty
	-- unless there is something to say (sealed, carried, about to despawn).
	local theme = BillboardThemes.Relic[tierId] or BillboardThemes.Relic.MANA_GEODE
	local bb = Instance.new("BillboardGui")
	bb.Name = "RelicBillboard"
	bb.Size = BillboardThemes.BillboardSize(theme)
	bb.StudsOffset = Vector3.new(0, 4.6, 0)
	bb.MaxDistance = theme.MaxDistance
	bb.AlwaysOnTop = theme.AlwaysOnTop
	bb.LightInfluence = 0
	bb.Parent = part

	local stack = Instance.new("UIListLayout")
	stack.HorizontalAlignment = Enum.HorizontalAlignment.Center
	stack.VerticalAlignment = Enum.VerticalAlignment.Bottom
	stack.SortOrder = Enum.SortOrder.LayoutOrder
	stack.Parent = bb

	local title = BillboardThemes.Text(bb, GildedGrimoire.Fonts.Title, spec.DisplayName, theme.NameSize, theme.Title)
	title.LayoutOrder = 1
	BillboardThemes.PaintTitle(title, theme)

	-- Base value at this floor, before Market and climb-streak bonuses.
	local payout = RelicConfig.PayoutOf(spec) -- economy Step 9: the re-anchored table while GemReanchor is on
	local stoneBonus = payout.PromotionStones or 0
	local valueText = string.format("%d Gems · %d Gold%s", math.round(payout.Gems * gemMult), math.round(payout.Gold * goldMult),
		if stoneBonus > 0 then string.format(" · +%d Stone%s", stoneBonus, if stoneBonus == 1 then "" else "s") else "")
	local valueLbl = BillboardThemes.Text(bb, GildedGrimoire.Fonts.Number, valueText, 13, Color3.fromRGB(255, 226, 140))
	valueLbl.Name = "ValueLabel"
	valueLbl.LayoutOrder = 2

	local statusLbl = BillboardThemes.Text(bb, GildedGrimoire.Fonts.Body, "", 12, Color3.fromRGB(238, 244, 251))
	statusLbl.Name = "StatusLabel"
	statusLbl.LayoutOrder = 3

	-- Relics are carried on purpose: hold the prompt. Walking past one never picks it up.
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "CarryRelicPrompt"
	prompt.ActionText = "Carry"
	prompt.ObjectText = spec.DisplayName
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.HoldDuration = 0.35
	prompt.MaxActivationDistance = 9.5
	prompt.RequiresLineOfSight = false
	prompt.Enabled = initialOwnerUserId == nil -- a fresh kill drop is sealed first
	prompt.Parent = part

	local now = os.clock()
	local relic: ActiveRelic = {
		FloorId=context.FloorId,RoomGeneration=context.RoomGeneration,
		RelicId = relicId,
		RewardMultiplier = goldMult,
		GemMultiplier = gemMult,
		TierId = tierId,
		Part = part,
		BillboardStatus = statusLbl,
		Weld = nil,
		Carrier = nil,
		LockedUserId = initialOwnerUserId,
		LockExpiresAt = initialOwnerUserId and (now + spec.InitialLockSeconds) or 0,
		LockKind = initialOwnerUserId and "SPAWN" or nil,
		Prompt = prompt,
		DespawnAt = now + spec.DespawnSeconds,
		KillerUserId = initialOwnerUserId or 0,
		OriginalOwnerUserId = initialOwnerUserId or 0,
		ProtectedForUserId = if protected then initialOwnerUserId else nil,
	}
	prompt.Triggered:Connect(function(player: Player)
		RelicService.TryPickupRelic(player, relic)
	end)

	ActiveRelics[relicId] = relic
	Tower.BroadcastAt(RelicStateRemote,relic,relicId, tierId, "SPAWN", initialOwnerUserId, relic.LockExpiresAt)
	return relic
end

function RelicService.TryPickupRelic(player: Player, relic: ActiveRelic): boolean
	local now = os.clock()
	if Tower.IsTransitioning(player) or not Tower.Same(Tower.GetState(player),relic) or ActiveRelics[relic.RelicId]~=relic or now>=relic.DespawnAt then return false end
	if relic.Carrier ~= nil or CarrierToRelic[player] ~= nil then
		return false
	end
	if relic.PickupBlockedUserId == player.UserId and now < (relic.PickupBlockedUntil or 0) then return false end
	if now < (PlayerStunnedUntil[player] or 0) then
		return false
	end
	if relic.ProtectedForUserId and relic.ProtectedForUserId ~= player.UserId then
		getDataManager().SendToast(player, "Protected relic|A new Master's first relic", "WARN")
		return false
	end
	if relic.TrainingFor and relic.TrainingFor ~= player.UserId then
		getDataManager().SendToast(player, "Not yours|A rival's lesson for another Master", "WARN")
		return false
	end
	local allowed, denial = LootDuel.CanPickUp(relic, player.UserId)
	if not allowed then
		getDataManager().SendToast(player, denial or "Can't carry this", "WARN")
		return false
	end
	if relic.LockedUserId and now < relic.LockExpiresAt then
		-- A fresh drop is sealed for everyone, its killer included. A fumble lock keeps it for the fumbler.
		if relic.LockKind ~= "FUMBLE" or relic.LockedUserId ~= player.UserId then
			return false
		end
	end
	if player.Character and player.Character:GetAttribute("SquadWiped") == true then
		local dm = getDataManager()
		dm.SendToast(player, "Squad down|Recover at your plot to carry relics", "WARN")
		return false
	end

	local hum, hrp = getCharacterParts(player)
	if not hum or not hrp or hum.Health <= 0 then
		return false
	end
	if (hrp.Position - relic.Part.Position).Magnitude > 9.5 then
		return false
	end

	relic.Part.Anchored = false
	relic.Part.CFrame = hrp.CFrame * CFrame.new(0, 5.2, 0)

	local weld = Instance.new("WeldConstraint")
	weld.Part0 = hrp
	weld.Part1 = relic.Part
	weld.Parent = relic.Part

	relic.Weld = weld
	relic.Carrier = player
	relic.Part:SetAttribute("RelicCarried", true)
	CarrierToRelic[player] = relic
	Tower.GetState(player).BankArmed = true
	if player.Character then
		player.Character:SetAttribute("CarryingRelic", relic.TierId)
		player.Character:SetAttribute("CarryingRelicId", relic.RelicId)
	end

	local dm = getDataManager()
	local spec = RelicConfig[relic.TierId]

	updateMasterMovementAttributes(player, now)
	local combat = _G.CombatSimulation
	local stolen = combat and combat.ReportRelicPickup and combat.ReportRelicPickup(player, relic.RelicId, relic.KillerUserId, spec.DisplayName)
	if not stolen then
		dm.SendToast(player, string.format("Carrying %s|Bank it at a sanctuary · -%d%% speed", spec.DisplayName, math.round(spec.WalkSpeedPenalty * 100)), "INFO")
	end
	if dm.ReportMilestone then dm.ReportMilestone(player, "PickedUpRelic") end
	Tower.BroadcastAt(RelicStateRemote,relic,relic.RelicId, relic.TierId, "PICKUP", player.UserId, 0)
	return true
end

-- The relic this player is carrying, if any (carry challenges, GDD 6.1).
function RelicService.GetCarriedRelic(player: Player): ActiveRelic?
	return CarrierToRelic[player]
end

-- Lightweight authoritative summary of the carried relic for guarded fast travel (hub-polish Step 1B).
function RelicService.GetCarriedRelicInfo(player: Player): { RelicId: number, TierId: string, DisplayName: string }?
	local relic = CarrierToRelic[player]
	if not relic then
		return nil
	end
	local spec = RelicConfig[relic.TierId]
	return {
		RelicId = relic.RelicId,
		TierId = relic.TierId,
		DisplayName = if spec and type(spec.DisplayName) == "string" then spec.DisplayName else relic.TierId,
	}
end

-- A relic this player owns lies on the ground on their floor (the guide's Bank step points at it).
function RelicService.HasOwnRelicOnFloor(player: Player): boolean
	local state = Tower.GetState(player)
	local now = os.clock()
	for _, relic in pairs(ActiveRelics) do
		if relic.Carrier == nil and relic.KillerUserId == player.UserId and now < relic.DespawnAt and Tower.Same(state, relic) then
			return true
		end
	end
	return false
end

function RelicService.GetRelic(relicId: number): ActiveRelic?
	return ActiveRelics[relicId]
end

-- Bounty duel payout: LootDuel.Resolve has already made the winner the relic's owner. Take it off
-- whoever carries it, set it at the winner's feet and pick it up for them when their hands are free.
function RelicService.GiveRelicTo(winner: Player, relicId: number)
	local relic = ActiveRelics[relicId]
	if not relic or not Tower.Same(Tower.GetState(winner), relic) then return end
	if relic.Carrier == winner then return end
	if relic.Carrier then RelicService.DropCarriedRelic(relic.Carrier) end
	local _, root = getCharacterParts(winner)
	if not root then return end
	relic.PickupBlockedUserId = nil
	relic.LockedUserId, relic.LockExpiresAt, relic.LockKind = nil, 0, nil
	if relic.Prompt then relic.Prompt.Enabled = true end
	relic.Part.Position = Tower.GroundDrop(relic, root.Position + root.CFrame.LookVector * 4, relic.Part.Size.Y / 2)
	RelicService.TryPickupRelic(winner, relic)
end

function RelicService.DropCarriedRelic(carrier: Player): boolean
	local relic = CarrierToRelic[carrier]
	if not relic then return false end
	Tower.CancelPending(carrier,"CARGO_CHANGED")
	if relic.Weld then
		relic.Weld:Destroy()
		relic.Weld = nil
	end
	local _, root = getCharacterParts(carrier)
	local position = root and (root.Position + root.CFrame.LookVector * 8) or relic.Part.Position
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = {carrier.Character or relic.Part, PhysicalRelicsFolder}
	local ground = Workspace:Raycast(position + Vector3.new(0, 8, 0), Vector3.new(0, -64, 0), params)
	relic.Part.Anchored = true
	relic.Part.Position = Tower.GroundDrop(relic,position,relic.Part.Size.Y/2)
	relic.Carrier = nil
	relic.Part:SetAttribute("RelicCarried", false)
	CarrierToRelic[carrier] = nil
	relic.LockedUserId = nil
	relic.LockExpiresAt = 0
	relic.PickupBlockedUserId = carrier.UserId
	relic.PickupBlockedUntil = os.clock() + 1.5
	if carrier.Character then
		carrier.Character:SetAttribute("CarryingRelic", nil)
		carrier.Character:SetAttribute("CarryingRelicId", nil)
	end
	updateMasterMovementAttributes(carrier, os.clock())
	Tower.BroadcastAt(RelicStateRemote,relic,relic.RelicId, relic.TierId, "DROP", carrier.UserId, 0)
	return true
end

function RelicService.FumbleRelicOnAoEHit(carrier: Player)
	local relic = CarrierToRelic[carrier]
	if not relic then
		return
	end

	Tower.CancelPending(carrier,"CARGO_CHANGED")
	local now = os.clock()
	if relic.Weld then
		relic.Weld:Destroy()
		relic.Weld = nil
	end

	local _, hrp = getCharacterParts(carrier)
	local dropPos = hrp and (hrp.Position + Vector3.new(2, 0, 2)) or relic.Part.Position

	relic.Carrier = nil
	relic.Part:SetAttribute("RelicCarried", false)
	CarrierToRelic[carrier] = nil
	if carrier.Character then
		carrier.Character:SetAttribute("CarryingRelic", nil)
		carrier.Character:SetAttribute("CarryingRelicId", nil)
	end

	relic.Part.Anchored = true
	relic.Part.Position = Tower.GroundDrop(relic,dropPos,relic.Part.Size.Y/2)
	relic.LockedUserId = carrier.UserId
	relic.LockExpiresAt = now + FUMBLE_OWNER_LOCK_SECONDS
	relic.LockKind = "FUMBLE"

	PlayerStunnedUntil[carrier] = math.max(PlayerStunnedUntil[carrier] or 0, now + FUMBLE_STUN_SECONDS)
	updateMasterMovementAttributes(carrier, now)

	local dm = getDataManager()
	dm.SendToast(carrier, string.format("Relic dropped|Stunned %.1fs · Yours for %.1fs", FUMBLE_STUN_SECONDS, FUMBLE_OWNER_LOCK_SECONDS), "WARN")
	Tower.BroadcastAt(RelicStateRemote,relic,relic.RelicId, relic.TierId, "FUMBLE", carrier.UserId, relic.LockExpiresAt)
end

-- `stolen`: the banker took this relic from another Master (a theft or a duel win).
local function awardRelicPayout(player: Player, spec: any, scalar: number, rewardMultiplier: number?, gemMultiplier: number?, stolen: boolean?)
	local dm = getDataManager()
	local profile = dm.GetProfile(player)
	if not profile then
		return
	end
	local marketMult = dm.GetMarketMultiplier and dm.GetMarketMultiplier(player) or 1.0
	-- Friend boost (GDD §4.8): more Gold while Roblox friends are in this server.
	marketMult *= dm.GetFriendBoostMultiplier and dm.GetFriendBoostMultiplier(player) or 1.0
	-- Potions (GDD §4.9): a Gold Potion multiplies the same Gold; a Gem Potion the relic's Gems.
	marketMult *= dm.GetPotionMultiplier and dm.GetPotionMultiplier(player, "Gold") or 1.0
	local gemPotion = dm.GetPotionMultiplier and dm.GetPotionMultiplier(player, "Gems") or 1.0
	-- Gold and Gems both scale with the floor the relic dropped on (separate slopes, TowerFloorConfig).
	-- Phase 6 M5: a relic banked during a climb streak pays more, Gold and gems alike.
	local streakMult = TowerRuns.RelicMultiplier(player)
	local payout = RelicConfig.PayoutOf(spec) -- economy Step 9: the re-anchored table while GemReanchor is on
	local gems, streakGems = TowerRun.RelicCredit(payout.Gems * scalar * (gemMultiplier or 1) * gemPotion, streakMult)
	local gold, streakGold = TowerRun.RelicCredit(payout.Gold * scalar * marketMult * (rewardMultiplier or 1), streakMult)
	local stones = payout.PromotionStones or 0

	profile.Currencies.Gems += gems
	profile.Currencies.Gold += gold
	if stones > 0 then
		profile.PitMaterials = profile.PitMaterials or {}
		profile.PitMaterials.PromotionStone = (profile.PitMaterials.PromotionStone or 0) + stones
	end
	TowerRuns.AddRelicPayout(player, gold, gems)
	if dm.AddPassXp and (gold > 0 or gems > 0 or stones > 0) then dm.AddPassXp(player, "RelicBanked") end
	if dm.ReportProgress and (gold > 0 or gems > 0 or stones > 0) then dm.ReportProgress(player, "RelicBanked", if stolen then "Stolen" else nil) end

	-- Apex Cores / Calamity Heart: a small chance of a free Exalted Archon
	if spec.BaseTierId == "CALAMITY_HEART" and dm.PostNews then
		dm.PostNews({ Kind = "HEART_BANKED", ActorUserId = player.UserId, ActorName = player.DisplayName, ItemName = spec.DisplayName })
	end
	if spec.BaseTierId == "CALAMITY_HEART" and math.random() <= HEART_ARCHON_CHANCE then
		local uuid, archon = dm.CreateHeroFromSeed("hero_archon", 1.10)
		profile.Heroes[uuid] = archon
		if dm.PostNews then
			dm.PostNews({ Kind = "ARCHON", ActorUserId = player.UserId, ActorName = player.DisplayName, ItemName = spec.DisplayName })
		end
	end

	local stoneText = if stones > 0 then string.format(", +%d Promotion Stone%s", stones, if stones == 1 then "" else "s") else ""
	dm.SendToast(
		player,
		string.format("Extracted %s (%d%%): +%d Gems, +%d Gold%s!", spec.DisplayName, math.round(scalar * 100), gems, gold, stoneText),
		"SUCCESS",
		{ RelicName = spec.DisplayName, Gems = gems, Gold = gold, StreakGems = streakGems, StreakGold = streakGold, PromotionStones = stones }
	)
	dm.SyncProfile(player)
end

local function destroyRelicInstance(relic: ActiveRelic)
	if relic.Carrier then
		local carrier = relic.Carrier
		CarrierToRelic[carrier] = nil
		if carrier.Character then
			carrier.Character:SetAttribute("CarryingRelic", nil)
		end
		relic.Carrier = nil
		updateMasterMovementAttributes(carrier, os.clock())
	end
	if relic.Weld then
		relic.Weld:Destroy()
	end
	if relic.Part then
		relic.Part:Destroy()
	end
	ActiveRelics[relic.RelicId] = nil
end

-- Removes a relic that lies on the ground (an abandoned Rival lesson). Carried relics stay.
function RelicService.RemoveRelic(relicId: number): boolean
	local relic = ActiveRelics[relicId]
	if not relic or relic.Carrier then return false end
	destroyRelicInstance(relic) -- as a natural despawn: clients drop the visual with the part
	return true
end

local function extractAtSanctuary(carrier: Player, floorOnly: boolean?)
	local location = Tower.GetState(carrier)
	if Tower.IsTransitioning(carrier) then return end
	if floorOnly and location.FloorId == 0 then return end
	local relic = CarrierToRelic[carrier]
	if not relic then return end
	local hum, root = getCharacterParts(carrier)
	if not hum or hum.Health <= 0 or not root or relic.Carrier ~= carrier
		or os.clock() >= relic.DespawnAt then return end
	local validPad = false
	local event = "EXTRACT_PRIVATE"
	if location.FloorId > 0 then
		local safety = Tower.GetSafety(location, root.Position)
		validPad = safety.CanBankCargo == true or SanctuaryRules.CanExtractFloor(location, relic, safety, Tower.IsTransitioning(carrier), os.clock())
		event = "EXTRACT_SAFE_ZONE"
	else
		for _, plot in PlotsFolder:GetChildren() do
			local pad = plot:FindFirstChild("PrivateExtractionPad")
			if plot:GetAttribute("OwnerUserId") == carrier.UserId and pad and pad:IsA("BasePart") then
				local at = pad.CFrame:PointToObjectSpace(root.Position)
				if math.abs(at.X)<=pad.Size.X/2+2 and math.abs(at.Z)<=pad.Size.Z/2+2 and at.Y>=-2 and at.Y<=12 then
					validPad=true
					break
				end
			end
		end
	end
	if not validPad then return end
	local dm = getDataManager()
	if not dm.GetProfile(carrier) then return end
	local spec = RelicConfig[relic.TierId]
	-- Reentrant calls cannot award the same authoritative relic twice.
	CarrierToRelic[carrier]=nil
	ActiveRelics[relic.RelicId]=nil
	awardRelicPayout(carrier,spec,1,relic.RewardMultiplier,relic.GemMultiplier,relic.OriginalOwnerUserId~=0 and relic.OriginalOwnerUserId~=carrier.UserId)
	Tower.BroadcastAt(RelicStateRemote,relic,relic.RelicId,relic.TierId,event,carrier.UserId,0)
	destroyRelicInstance(relic)
end

function RelicService.StoreCarriedRelic(carrier: Player, location: any?): boolean
	local relic = CarrierToRelic[carrier]
	if not relic then return false end
	local dm = getDataManager()
	if not dm.GetProfile(carrier) then return false end
	local spec = RelicConfig[relic.TierId]
	if not spec then return false end

	local loc = location or Tower.GetState(carrier)
	local event = if loc and type(loc.FloorId) == "number" and loc.FloorId > 0 then "EXTRACT_SAFE_ZONE" else "EXTRACT_PRIVATE"
	CarrierToRelic[carrier] = nil
	ActiveRelics[relic.RelicId] = nil
	awardRelicPayout(carrier, spec, 1, relic.RewardMultiplier, relic.GemMultiplier, relic.OriginalOwnerUserId ~= 0 and relic.OriginalOwnerUserId ~= carrier.UserId)
	Tower.BroadcastAt(RelicStateRemote, relic, relic.RelicId, relic.TierId, event, carrier.UserId, 0)
	destroyRelicInstance(relic)
	return true
end

function RelicService.ExtractInFloorSafeZone(carrier: Player)
	local hum, root = getCharacterParts(carrier)
	if not root then return end
	local loc = Tower.GetState(carrier)
	local safety = Tower.GetSafety(loc, root.Position)
	if safety and safety.CanBankCargo == true then
		RelicService.StoreCarriedRelic(carrier, loc)
	else
		extractAtSanctuary(carrier, true)
	end
end

function RelicService.ExtractOnPrivatePad(carrier: Player)
	extractAtSanctuary(carrier)
end
-- Billboard and prompt writes replicate to every client, so only write when the value changes.
local LOCKED_COLOR = Color3.fromRGB(255, 175, 45)
local OPEN_COLOR = Color3.fromRGB(95, 255, 135)
local CARRIED_COLOR = Color3.fromRGB(255, 235, 115)
local EXPIRING_COLOR = Color3.fromRGB(255, 120, 110)
local DESPAWN_WARNING_SECONDS = 20
local lastStatusText: { [any]: string } = setmetatable({}, { __mode = "k" }) :: any

local function setStatus(relic: any, text: string, color: Color3)
	local label = relic.BillboardStatus
	if not label or lastStatusText[relic] == text then
		return
	end
	lastStatusText[relic] = text
	label.Text = text
	if label.TextColor3 ~= color then
		label.TextColor3 = color
	end
end

local function setPromptEnabled(prompt: ProximityPrompt, enabled: boolean)
	if prompt.Enabled ~= enabled then
		prompt.Enabled = enabled
	end
end

-- Heartbeat for Relic Pickups, Billboard Timers & Extraction Pad Detection
local function stepRelics()
	local now = os.clock()

	for _, relic in pairs(ActiveRelics) do
		local spec = RelicConfig[relic.TierId]
		if now>=relic.DespawnAt then destroyRelicInstance(relic);continue end
		if relic.Carrier == nil then
			if now >= relic.DespawnAt then
				destroyRelicInstance(relic)
			else
				if relic.BillboardStatus then
					-- Whole seconds only: the label replicates to every client, so it should change at most once a second.
					local remDespawn = math.max(0, math.ceil(relic.DespawnAt - now))
					local remLock = math.max(0, math.ceil(relic.LockExpiresAt - now))
					if relic.LockedUserId and now < relic.LockExpiresAt and relic.LockKind ~= "FUMBLE" then
						setStatus(relic, `Sealed {remLock}s`, LOCKED_COLOR)
					elseif relic.LockedUserId and now < relic.LockExpiresAt then
						setStatus(relic, `Locked {remLock}s`, LOCKED_COLOR)
					elseif remDespawn <= DESPAWN_WARNING_SECONDS then
						setStatus(relic, `Vanishes in {remDespawn}s`, EXPIRING_COLOR)
					elseif relic.ProtectedForUserId then
						setStatus(relic, "Protected", LOCKED_COLOR)
					else
						-- Nothing to say: the Carry prompt already tells the player what to do.
						setStatus(relic, "", OPEN_COLOR)
					end
				end
				-- Pickup is only ever through the prompt (Triggered above); there is no walk-over pickup.
				if relic.Prompt then
					setPromptEnabled(relic.Prompt, not (relic.LockedUserId and now < relic.LockExpiresAt and relic.LockKind ~= "FUMBLE"))
				end
			end
		else
			-- Carried relics extract at floor sanctuaries or the owner's Hub pad.
			if relic.Prompt then setPromptEnabled(relic.Prompt, false) end
			local carrier = relic.Carrier
			local _, hrp = getCharacterParts(carrier)
			if hrp then
				if relic.BillboardStatus then
					setStatus(relic, carrier.DisplayName, CARRIED_COLOR)
				end

				local loc = Tower.GetState(carrier)
				local safety = Tower.GetSafety(loc, hrp.Position)
				if safety and safety.CanBankCargo == true and not Tower.IsTransitioning(carrier) then
					RelicService.StoreCarriedRelic(carrier, loc)
				else
					RelicService.ExtractOnPrivatePad(carrier)
				end
			end
		end
	end

	for _, player in ipairs(Players:GetPlayers()) do
		if CarrierToRelic[player] or (PlayerStunnedUntil[player] and now <= PlayerStunnedUntil[player] + 0.5) then
			updateMasterMovementAttributes(player, now)
		end
	end
end
-- 10 Hz is plenty for timers (whole seconds), prompt gating and pad detection; 60 Hz cost the
-- server a full relic pass every frame.
local RELIC_STEP_INTERVAL = 0.1
local relicAccumulator = 0
RunService.Heartbeat:Connect(function(dt: number)
	relicAccumulator += dt
	if relicAccumulator < RELIC_STEP_INTERVAL then return end
	relicAccumulator = 0
	debug.profilebegin("RelicService")
	stepRelics()
	debug.profileend()
end)

local function handleRelicCarrierDeath(player: Player)
	local relic = CarrierToRelic[player]
	if relic then
		RelicService.DropCarriedRelic(player)
		relic.LockedUserId = nil
		relic.LockExpiresAt = 0
	end
end

local function bindRelicCharacter(player: Player, char: Model)
	local hum = char:WaitForChild("Humanoid", 5) :: Humanoid?
	if hum then
		hum.Died:Connect(function()
			handleRelicCarrierDeath(player)
		end)
	end
	char.Destroying:Connect(function()
		handleRelicCarrierDeath(player)
	end)
end

local function handleRelicPlayer(player: Player)
	player.CharacterAdded:Connect(function(char)
		bindRelicCharacter(player, char)
	end)
	if player.Character then
		bindRelicCharacter(player, player.Character)
	end
	player.CharacterRemoving:Connect(function()
		handleRelicCarrierDeath(player)
	end)
end

Players.PlayerAdded:Connect(handleRelicPlayer)
for _, p in ipairs(Players:GetPlayers()) do
	handleRelicPlayer(p)
end

Players.PlayerRemoving:Connect(function(player: Player)
	handleRelicCarrierDeath(player)
	PlayerStunnedUntil[player] = nil
end)

Tower.RegisterAdapter("Relic",{
 CaptureCargo=function(player) return CarrierToRelic[player] end,
 DropCargo=function(player)
  local relic=CarrierToRelic[player]
  if relic then RelicService.DropCarriedRelic(player);relic.LockedUserId=nil;relic.LockExpiresAt=0 end
 end,
 StoreCargo=function(player, loc) return RelicService.StoreCarriedRelic(player, loc) end,
 Pins=function(id,gen) for _,relic in pairs(ActiveRelics) do if relic.FloorId==id and relic.RoomGeneration==gen then return true end end;return false end,
})
if RunService:IsStudio() then RelicService.DebugRelics=function() return ActiveRelics,CarrierToRelic end end
_G.RelicService = RelicService
