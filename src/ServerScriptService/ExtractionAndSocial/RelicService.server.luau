--!strict
-- ServerScriptService/ExtractionAndSocial/RelicService.server.luau
-- Physical Relic Extraction, Back-Stack Satchel Welding, Fumbles & Sanctuary/Plot Banking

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
local RelicSatchel = require(Shared.Util.RelicSatchel)
local DiscoveryRules = require(Shared.Util.DiscoveryRules)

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
	Billboard: BillboardGui?,
	BillboardStatus: TextLabel?,
	Weld: WeldConstraint?,
	StackIndex: number?, -- 1-based position in the carrier's back stack
	Carrier: Player?,
	LockedUserId: number?,
	LockExpiresAt: number,
	-- "SPAWN": a fresh drop is sealed for everyone (its killer too) until LockExpiresAt.
	-- "FUMBLE": only LockedUserId may take it back until LockExpiresAt.
	LockKind: string?,
	Prompt: ProximityPrompt?,
	DespawnAt: number,
	RemainingDespawn: number?, -- paused ground despawn seconds saved while carried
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
local HEART_ARCHON_CHANCE = 0.10 -- Hearts drop from Alphas now, so a free Legendary Archon stays a rare jackpot

local Tower = require(script.Parent.Parent.Core.TowerFloorService)
Tower.Init()
local RelicService = {}
local NextRelicId = 1
local ActiveRelics: { [number]: ActiveRelic } = {}
local Satchels: { [Player]: { ActiveRelic } } = {}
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

local function getCapacity(player: Player): number
	local dm = _G.DataManager
	local profile = dm and dm.GetProfile and dm.GetProfile(player)
	return RelicSatchel.Capacity(profile and profile.FortressTree)
end

function RelicService.GetCapacity(player: Player): number
	return getCapacity(player)
end

function RelicService.StunPlayer(player: Player, durationSec: number)
	local now = os.clock()
	PlayerStunnedUntil[player] = math.max(PlayerStunnedUntil[player] or 0, now + durationSec)
end

local function syncCarrierAttributes(player: Player)
	local char = player.Character
	if not char then
		return
	end
	local satchel = Satchels[player]
	if satchel and #satchel > 0 then
		local top = satchel[#satchel]
		char:SetAttribute("CarryingRelic", top.TierId)
		char:SetAttribute("CarryingRelicId", top.RelicId)
		char:SetAttribute("CarryingRelicCount", #satchel)
	else
		char:SetAttribute("CarryingRelic", nil)
		char:SetAttribute("CarryingRelicId", nil)
		char:SetAttribute("CarryingRelicCount", nil)
	end
end

local function refreshSatchelVisuals(player: Player)
	local char = player.Character
	if not char then
		return
	end
	local head = char:FindFirstChild("Head")
	local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local satchel = Satchels[player]
	local count = if satchel then #satchel else 0

	if count == 0 then
		local oldBb = head and head:FindFirstChild("SatchelBillboard")
		if oldBb then oldBb:Destroy() end
		local oldGlow = hrp and hrp:FindFirstChild("SatchelGlow")
		if oldGlow then oldGlow:Destroy() end
		return
	end

	-- What this carrier would bank (their own progress caps the re-anchor Gem scale).
	local dm = getDataManager()
	local profile = dm and dm.GetProfile and dm.GetProfile(player)
	local totalGems = RelicSatchel.Value(satchel, profile and profile.HighestClearedFloor or 0)
	local cap = getCapacity(player)
	local highest = RelicSatchel.HighestSpec(satchel)
	local line = RelicSatchel.FormatValueLine(count, totalGems)
	local theme = if highest then (BillboardThemes.Relic[highest.TierId] or BillboardThemes.Relic.MANA_GEODE) else BillboardThemes.Relic.MANA_GEODE
	local textColor = if theme then theme.Title else Color3.fromRGB(255, 226, 140)
	local glowColor = if highest then highest.Color else Color3.fromRGB(255, 226, 140)
	local brightness, range = RelicSatchel.GlowIntensity(count, cap)

	if head then
		local offsetY = RelicSatchel.BillboardOffsetY(count)
		local bb = head:FindFirstChild("SatchelBillboard") :: BillboardGui?
		if not bb then
			local created = Instance.new("BillboardGui")
			created.Name = "SatchelBillboard"
			created.Size = UDim2.fromOffset(280, 28)
			created.StudsOffset = Vector3.new(0, offsetY, 0)
			created.AlwaysOnTop = true
			created.MaxDistance = RelicConfig.Satchel.BillboardMaxDistance
			created.LightInfluence = 0
			local lbl = BillboardThemes.Text(created, GildedGrimoire.Fonts.Number, line, 16, textColor)
			lbl.Name = "ValueLabel"
			created.Parent = head
			bb = created
		else
			local targetOffset = Vector3.new(0, offsetY, 0)
			if bb.StudsOffset ~= targetOffset then
				bb.StudsOffset = targetOffset
			end
		end
		local lbl = bb and bb:FindFirstChild("ValueLabel") :: TextLabel?
		if lbl then
			if lbl.Text ~= line then lbl.Text = line end
			if lbl.TextColor3 ~= textColor then lbl.TextColor3 = textColor end
		end
	end

	if hrp then
		local light = hrp:FindFirstChild("SatchelGlow") :: PointLight?
		if not light then
			local created = Instance.new("PointLight")
			created.Name = "SatchelGlow"
			created.Shadows = false
			created.Parent = hrp
			light = created
		end
		if light then
			light.Color = glowColor
			light.Brightness = brightness
			light.Range = range
		end
	end
end

function RelicService.RefreshSatchelVisuals(player: Player)
	refreshSatchelVisuals(player)
end

local function setPromptEnabled(prompt: ProximityPrompt, enabled: boolean)
	if prompt.Enabled ~= enabled then
		prompt.Enabled = enabled
	end
end

local function reweldSatchel(player: Player)
	local _, hrp = getCharacterParts(player)
	local satchel = Satchels[player]
	if not hrp or not satchel then
		return
	end
	for i, relic in ipairs(satchel) do
		if relic.Billboard and relic.Billboard.Enabled then
			relic.Billboard.Enabled = false
		end
		if relic.Prompt then
			setPromptEnabled(relic.Prompt, false)
		end
		relic.Part:SetAttribute("RelicCarried", true)
		relic.Part:SetAttribute("RelicStackIndex", i)

		local weldOk = relic.Weld ~= nil
			and relic.Weld.Parent == relic.Part
			and relic.Weld.Part0 == hrp
			and relic.Weld.Part1 == relic.Part
			and relic.StackIndex == i
		if not weldOk then
			if relic.Weld then
				relic.Weld:Destroy()
				relic.Weld = nil
			end
			relic.Part.Anchored = false
			relic.Part.CFrame = hrp.CFrame * RelicSatchel.StackOffset(i)
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = hrp
			weld.Part1 = relic.Part
			weld.Parent = relic.Part
			relic.Weld = weld
			relic.StackIndex = i
		end
	end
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

	local satchel = Satchels[player]
	if not satchel or #satchel == 0 then
		local prevMult = char:GetAttribute("RelicSpeedMultiplier")
		if prevMult ~= nil then
			char:SetAttribute("RelicSpeedMultiplier", nil)
			hum.WalkSpeed = BASE_WALKSPEED
			hum.JumpPower = BASE_JUMPPOWER
		end
		return
	end

	local multiplier = RelicSatchel.SpeedMultiplier(satchel)
	local targetJump = if RelicSatchel.DisablesJump(satchel) then 0 else BASE_JUMPPOWER
	if char:GetAttribute("RelicSpeedMultiplier") ~= multiplier then
		char:SetAttribute("RelicSpeedMultiplier", multiplier)
		hum.WalkSpeed = BASE_WALKSPEED * multiplier
	end
	if hum.JumpPower ~= targetJump then
		hum.JumpPower = targetJump
	end
end

local function fanDropPosition(hrp: BasePart?, fallback: Vector3, index: number, total: number, singleForward: number): Vector3
	if not hrp then
		return fallback
	end
	if total <= 1 then
		return hrp.Position + hrp.CFrame.LookVector * singleForward
	end
	local radius = math.min(7.0, 3.5 + total * 0.5)
	local angle = (index - 1) * (math.pi * 2 / total)
	return hrp.Position + Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
end

-- Detaches a single relic from `carrier`'s satchel and places it on the ground at `dropPos`,
-- leaving the rest of `carrier`'s satchel intact and re-welded on their back.
local function detachSingleRelic(carrier: Player, relic: ActiveRelic, dropPos: Vector3, now: number)
	local satchel = Satchels[carrier]
	if satchel then
		for i, item in ipairs(satchel) do
			if item == relic then
				table.remove(satchel, i)
				break
			end
		end
		if #satchel == 0 then
			Satchels[carrier] = nil
		end
	end
	if relic.Weld then
		relic.Weld:Destroy()
		relic.Weld = nil
	end
	relic.StackIndex = nil
	relic.Carrier = nil
	local spec = RelicConfig[relic.TierId] or RelicConfig.MANA_GEODE
	relic.DespawnAt = now + (relic.RemainingDespawn or spec.DespawnSeconds)
	relic.RemainingDespawn = nil
	relic.Part.Anchored = true
	relic.Part.Position = Tower.GroundDrop(relic, dropPos, relic.Part.Size.Y / 2)
	relic.Part:SetAttribute("RelicCarried", false)
	relic.Part:SetAttribute("RelicStackIndex", nil)
	if relic.Billboard then
		relic.Billboard.Enabled = true
	end
	reweldSatchel(carrier)
	syncCarrierAttributes(carrier)
	refreshSatchelVisuals(carrier)
	updateMasterMovementAttributes(carrier, now)
end

function RelicService.SpawnRelic(tierId: RelicTierId, worldPos: Vector3, initialOwnerUserId: number?, protected: boolean?): ActiveRelic
	local spec = RelicConfig[tierId] or RelicConfig.MANA_GEODE
	local context = assert(Tower.ContextAt(worldPos), "Relic spawn outside room")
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

	-- World-space relic label (Doc 4 Section 5.1): no plate, three short lines. Hidden while carried
	-- (the carrier's SatchelBillboard replaces per-relic billboards).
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
	local valueText = string.format("%d Gems · %d Gold%s", math.round(payout.Gems * gemMult * RelicConfig.GemScale(spec)), math.round(payout.Gold * goldMult),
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
	-- A fresh kill drop of a sealed tier (Core, Heart) is sealed first; Geodes and Urns have no seal.
	local sealed = initialOwnerUserId ~= nil and spec.InitialLockSeconds > 0
	prompt.Enabled = not sealed
	prompt.Parent = part

	local now = os.clock()
	local relic: ActiveRelic = {
		FloorId = context.FloorId,
		RoomGeneration = context.RoomGeneration,
		RelicId = relicId,
		RewardMultiplier = goldMult,
		GemMultiplier = gemMult,
		TierId = tierId,
		Part = part,
		Billboard = bb,
		BillboardStatus = statusLbl,
		Weld = nil,
		StackIndex = nil,
		Carrier = nil,
		LockedUserId = if sealed then initialOwnerUserId else nil,
		LockExpiresAt = if sealed then now + spec.InitialLockSeconds else 0,
		LockKind = if sealed then "SPAWN" else nil,
		Prompt = prompt,
		DespawnAt = now + spec.DespawnSeconds,
		RemainingDespawn = nil,
		KillerUserId = initialOwnerUserId or 0,
		OriginalOwnerUserId = initialOwnerUserId or 0,
		ProtectedForUserId = if protected then initialOwnerUserId else nil,
	}
	prompt.Triggered:Connect(function(player: Player)
		RelicService.TryPickupRelic(player, relic)
	end)

	ActiveRelics[relicId] = relic
	Tower.BroadcastAt(RelicStateRemote, relic, relicId, tierId, "SPAWN", initialOwnerUserId, relic.LockExpiresAt)
	return relic
end

function RelicService.TryPickupRelic(player: Player, relic: ActiveRelic, silentFull: boolean?): boolean
	local now = os.clock()
	if Tower.IsTransitioning(player) or not Tower.Same(Tower.GetState(player), relic) or ActiveRelics[relic.RelicId] ~= relic or now >= relic.DespawnAt then
		return false
	end
	if relic.Carrier ~= nil then
		return false
	end
	local dm = getDataManager()
	local satchel = Satchels[player]
	local cap = getCapacity(player)
	if satchel and #satchel >= cap then
		if not silentFull then
			dm.SendToast(player, string.format("Satchel full|Bank first · %d/%d", #satchel, cap), "WARN")
		end
		return false
	end
	if relic.PickupBlockedUserId == player.UserId and now < (relic.PickupBlockedUntil or 0) then
		return false
	end
	if now < (PlayerStunnedUntil[player] or 0) then
		return false
	end
	if relic.ProtectedForUserId and relic.ProtectedForUserId ~= player.UserId then
		dm.SendToast(player, "Protected relic|A new Master's first relic", "WARN")
		return false
	end
	if relic.TrainingFor and relic.TrainingFor ~= player.UserId then
		dm.SendToast(player, "Not yours|A rival's lesson for another Master", "WARN")
		return false
	end
	local allowed, denial = LootDuel.CanPickUp(relic, player.UserId)
	if not allowed then
		dm.SendToast(player, denial or "Can't carry this", "WARN")
		return false
	end
	if relic.LockedUserId and now < relic.LockExpiresAt then
		-- A fresh drop is sealed for everyone, its killer included. A fumble lock keeps it for the fumbler.
		if relic.LockKind ~= "FUMBLE" or relic.LockedUserId ~= player.UserId then
			return false
		end
	end
	if player.Character and player.Character:GetAttribute("SquadWiped") == true then
		dm.SendToast(player, "Squad down|Recover at your plot to carry relics", "WARN")
		return false
	end
	-- Taking another Master's relic starts a contest that ends in a squad duel here, so it needs a hero standing in
	-- this room (a Master whose squad is on another floor could steal but never be dueled).
	local combat = _G.CombatSimulation
	if relic.KillerUserId ~= 0 and relic.KillerUserId ~= player.UserId and combat and combat.StandingHeroes
		and combat.StandingHeroes(player, relic) < 1 then
		dm.SendToast(player, "Squad not here|Bring a standing hero to this floor to take another Master's relic", "WARN")
		return false
	end

	local hum, hrp = getCharacterParts(player)
	if not hum or not hrp or hum.Health <= 0 then
		return false
	end
	if (hrp.Position - relic.Part.Position).Magnitude > 9.5 then
		return false
	end

	-- Pause the ground despawn clock while carried; resumes from RemainingDespawn if dropped.
	relic.RemainingDespawn = math.max(1, relic.DespawnAt - now)
	relic.Carrier = player
	if not satchel then
		satchel = {}
		Satchels[player] = satchel
	end
	table.insert(satchel, relic)
	Tower.GetState(player).BankArmed = true

	reweldSatchel(player)
	syncCarrierAttributes(player)
	refreshSatchelVisuals(player)
	updateMasterMovementAttributes(player, now)

	local spec = RelicConfig[relic.TierId]
	local speedPenaltyPct = math.round((1 - RelicSatchel.SpeedMultiplier(satchel)) * 100)
	local stolen = combat and combat.ReportRelicPickup and combat.ReportRelicPickup(player, relic.RelicId, relic.KillerUserId, spec.DisplayName)
	if not stolen then
		if cap > 1 then
			dm.SendToast(player, string.format("Carrying %s (%d/%d)|Bank at a sanctuary · -%d%% speed", spec.DisplayName, #satchel, cap, speedPenaltyPct), "INFO")
		else
			dm.SendToast(player, string.format("Carrying %s|Bank it at a sanctuary · -%d%% speed", spec.DisplayName, speedPenaltyPct), "INFO")
		end
	end
	if dm.ReportMilestone then dm.ReportMilestone(player, "PickedUpRelic") end
	Tower.BroadcastAt(RelicStateRemote, relic, relic.RelicId, relic.TierId, "PICKUP", player.UserId, 0)
	if relic.TrainingFor == player.UserId and _G.RivalLesson and _G.RivalLesson.OnRelicPickedUp then
		_G.RivalLesson.OnRelicPickedUp(player, relic.RelicId)
	end
	return true
end

-- The top relic this player is carrying, if any (kept for legacy callers).
function RelicService.GetCarriedRelic(player: Player): ActiveRelic?
	local satchel = Satchels[player]
	return if satchel and #satchel > 0 then satchel[#satchel] else nil
end

-- Shallow copy of all relics currently in this player's satchel, ordered by pickup.
function RelicService.GetSatchel(player: Player): { ActiveRelic }
	local satchel = Satchels[player]
	if not satchel or #satchel == 0 then
		return {}
	end
	return table.clone(satchel)
end

-- Lightweight authoritative summaries of all carried relics (TravelGuard / PlotManager).
function RelicService.GetSatchelInfo(player: Player): { { RelicId: number, TierId: string, DisplayName: string } }
	local satchel = Satchels[player]
	local info = {}
	if not satchel then
		return info
	end
	for _, relic in ipairs(satchel) do
		local spec = RelicConfig[relic.TierId]
		table.insert(info, {
			RelicId = relic.RelicId,
			TierId = relic.TierId,
			DisplayName = if spec and type(spec.DisplayName) == "string" then spec.DisplayName else relic.TierId,
		})
	end
	return info
end

-- Legacy single-relic summary: returns the top carried relic's info, or nil.
function RelicService.GetCarriedRelicInfo(player: Player): { RelicId: number, TierId: string, DisplayName: string }?
	local info = RelicService.GetSatchelInfo(player)
	return if #info > 0 then info[#info] else nil
end

-- True when any relic in this player's satchel originally belonged to someone else (a Rival or another Master).
function RelicService.IsCarryingStolenRelic(player: Player): boolean
	local satchel = Satchels[player]
	if not satchel then
		return false
	end
	for _, relic in ipairs(satchel) do
		if relic.OriginalOwnerUserId ~= 0 and relic.OriginalOwnerUserId ~= player.UserId then
			return true
		end
	end
	return false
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

-- Duel payout: LootDuel.Resolve has already made `winner` the owner of each prize relic and
-- locked the loser out. Detaches ONLY the prize relics off whoever carries them (so a defeated
-- Master keeps the rest of their satchel), sets them at `winner`'s feet, and picks up as many
-- as fit in `winner`'s satchel; any overflow stays on the ground owned by `winner`.
function RelicService.GiveRelicsTo(winner: Player, relicIds: { number })
	local _, root = getCharacterParts(winner)
	if not root then return end
	local winnerState = Tower.GetState(winner)
	local now = os.clock()
	local toTransfer: { ActiveRelic } = {}
	for _, relicId in ipairs(relicIds) do
		local relic = ActiveRelics[relicId]
		if relic and relic.Carrier ~= winner and Tower.Same(winnerState, relic) then
			table.insert(toTransfer, relic)
		end
	end
	for i, relic in ipairs(toTransfer) do
		local dropPos = fanDropPosition(root, root.Position + root.CFrame.LookVector * 4, i, #toTransfer, 4)
		if relic.Carrier then
			local prevCarrier = relic.Carrier
			detachSingleRelic(prevCarrier, relic, dropPos, now)
			Tower.BroadcastAt(RelicStateRemote, relic, relic.RelicId, relic.TierId, "DROP", prevCarrier.UserId, 0)
		else
			relic.Part.Position = Tower.GroundDrop(relic, dropPos, relic.Part.Size.Y / 2)
		end
		relic.PickupBlockedUserId = nil
		relic.PickupBlockedUntil = nil
		relic.LockedUserId, relic.LockExpiresAt, relic.LockKind = nil, 0, nil
		if relic.Prompt then setPromptEnabled(relic.Prompt, true) end
		RelicService.TryPickupRelic(winner, relic, true)
	end
end

function RelicService.GiveRelicTo(winner: Player, relicId: number)
	RelicService.GiveRelicsTo(winner, { relicId })
end

-- Spills the entire satchel in a ring around the carrier.
function RelicService.DropCarriedRelic(carrier: Player, clearLocks: boolean?): boolean
	local satchel = Satchels[carrier]
	if not satchel or #satchel == 0 then
		return false
	end
	Tower.CancelPending(carrier, "CARGO_CHANGED")
	local snapshot = table.clone(satchel)
	Satchels[carrier] = nil
	local now = os.clock()
	local _, root = getCharacterParts(carrier)

	for i, relic in ipairs(snapshot) do
		if relic.Weld then
			relic.Weld:Destroy()
			relic.Weld = nil
		end
		relic.StackIndex = nil
		relic.Carrier = nil
		local spec = RelicConfig[relic.TierId] or RelicConfig.MANA_GEODE
		relic.DespawnAt = now + (relic.RemainingDespawn or spec.DespawnSeconds)
		relic.RemainingDespawn = nil
		local pos = fanDropPosition(root, relic.Part.Position, i, #snapshot, 8)
		relic.Part.Anchored = true
		relic.Part.Position = Tower.GroundDrop(relic, pos, relic.Part.Size.Y / 2)
		relic.Part:SetAttribute("RelicCarried", false)
		relic.Part:SetAttribute("RelicStackIndex", nil)
		if relic.Billboard then
			relic.Billboard.Enabled = true
		end
		relic.LockedUserId = nil
		relic.LockExpiresAt = 0
		relic.LockKind = nil
		if clearLocks then
			relic.PickupBlockedUserId = nil
			relic.PickupBlockedUntil = nil
		else
			relic.PickupBlockedUserId = carrier.UserId
			relic.PickupBlockedUntil = now + 1.5
		end
		Tower.BroadcastAt(RelicStateRemote, relic, relic.RelicId, relic.TierId, "DROP", carrier.UserId, 0)
	end

	syncCarrierAttributes(carrier)
	refreshSatchelVisuals(carrier)
	updateMasterMovementAttributes(carrier, now)
	return true
end

function RelicService.FumbleRelicOnAoEHit(carrier: Player)
	local satchel = Satchels[carrier]
	if not satchel or #satchel == 0 then
		return
	end

	Tower.CancelPending(carrier, "CARGO_CHANGED")
	local now = os.clock()
	local snapshot = table.clone(satchel)
	Satchels[carrier] = nil
	local _, hrp = getCharacterParts(carrier)

	for i, relic in ipairs(snapshot) do
		if relic.Weld then
			relic.Weld:Destroy()
			relic.Weld = nil
		end
		relic.StackIndex = nil
		relic.Carrier = nil
		local spec = RelicConfig[relic.TierId] or RelicConfig.MANA_GEODE
		relic.DespawnAt = now + (relic.RemainingDespawn or spec.DespawnSeconds)
		relic.RemainingDespawn = nil
		local dropPos = if #snapshot == 1
			then (if hrp then hrp.Position + Vector3.new(2, 0, 2) else relic.Part.Position)
			else fanDropPosition(hrp, relic.Part.Position, i, #snapshot, 4)
		relic.Part.Anchored = true
		relic.Part.Position = Tower.GroundDrop(relic, dropPos, relic.Part.Size.Y / 2)
		relic.Part:SetAttribute("RelicCarried", false)
		relic.Part:SetAttribute("RelicStackIndex", nil)
		if relic.Billboard then
			relic.Billboard.Enabled = true
		end
		relic.LockedUserId = carrier.UserId
		relic.LockExpiresAt = now + FUMBLE_OWNER_LOCK_SECONDS
		relic.LockKind = "FUMBLE"
		Tower.BroadcastAt(RelicStateRemote, relic, relic.RelicId, relic.TierId, "FUMBLE", carrier.UserId, relic.LockExpiresAt)
	end

	syncCarrierAttributes(carrier)
	refreshSatchelVisuals(carrier)
	PlayerStunnedUntil[carrier] = math.max(PlayerStunnedUntil[carrier] or 0, now + FUMBLE_STUN_SECONDS)
	updateMasterMovementAttributes(carrier, now)

	local dm = getDataManager()
	local headline = if #snapshot == 1 then "Relic dropped" else string.format("%d relics dropped", #snapshot)
	dm.SendToast(carrier, string.format("%s|Stunned %.1fs · Yours for %.1fs", headline, FUMBLE_STUN_SECONDS, FUMBLE_OWNER_LOCK_SECONDS), "WARN")
end

local function destroyRelicInstance(relic: ActiveRelic)
	if relic.Carrier then
		local carrier = relic.Carrier
		local satchel = Satchels[carrier]
		if satchel then
			for i, item in ipairs(satchel) do
				if item == relic then
					table.remove(satchel, i)
					break
				end
			end
			if #satchel == 0 then
				Satchels[carrier] = nil
			end
		end
		relic.Carrier = nil
		reweldSatchel(carrier)
		syncCarrierAttributes(carrier)
		refreshSatchelVisuals(carrier)
		updateMasterMovementAttributes(carrier, os.clock())
	end
	if relic.Weld then
		relic.Weld:Destroy()
		relic.Weld = nil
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

-- Banks every relic currently in `carrier`'s satchel in one trip with one combined toast,
-- keeping per-relic side effects (Heart news, Archon roll, ReportProgress, Pass XP, stolen flag).
local function bankSatchel(carrier: Player, event: string): boolean
	local satchel = Satchels[carrier]
	if not satchel or #satchel == 0 then
		return false
	end
	local dm = getDataManager()
	local profile = dm.GetProfile(carrier)
	if not profile then
		return false
	end

	-- Clear satchel and ActiveRelics upfront so reentrant calls cannot pay out twice.
	local snapshot = table.clone(satchel)
	Satchels[carrier] = nil
	for _, relic in ipairs(snapshot) do
		ActiveRelics[relic.RelicId] = nil
	end

	local marketMult = dm.GetMarketMultiplier and dm.GetMarketMultiplier(carrier) or 1.0
	-- Friend boost (GDD §4.8): more Gold while Roblox friends are in this server.
	marketMult *= dm.GetFriendBoostMultiplier and dm.GetFriendBoostMultiplier(carrier) or 1.0
	-- Potions (GDD §4.9): a Gold Potion multiplies the same Gold; a Gem Potion the relic's Gems.
	marketMult *= dm.GetPotionMultiplier and dm.GetPotionMultiplier(carrier, "Gold") or 1.0
	local gemPotion = dm.GetPotionMultiplier and dm.GetPotionMultiplier(carrier, "Gems") or 1.0
	-- Phase 6 M5: a relic banked during a climb streak pays more, Gold and gems alike.
	local streakMult = TowerRuns.RelicMultiplier(carrier)

	local totalGems, totalGold, totalStones = 0, 0, 0
	local totalStreakGems, totalStreakGold = 0, 0
	local singleSpecName = ""
	local bankedReports: { boolean } = {}
	local newRelics = 0

	for _, relic in ipairs(snapshot) do
		local spec = RelicConfig[relic.TierId] or RelicConfig.MANA_GEODE
		singleSpecName = spec.DisplayName
		-- The Relic Index (GDD §5.5.1) counts every banked biome relic; the first bank of one adds it to the index.
		if spec.BiomeIndex and DiscoveryRules.RecordRelic(profile, spec.TierId) then
			newRelics += 1
		end
		local payout = RelicConfig.PayoutOf(spec)
		-- GemScale: the biome's re-anchor Gem scale, capped at the banker's own progress (RelicConfig.GemScale).
		local gemScale = RelicConfig.GemScale(spec, profile.HighestClearedFloor or 0)
		local gems, streakGems = TowerRun.RelicCredit(payout.Gems * (relic.GemMultiplier or 1) * gemScale * gemPotion, streakMult)
		local gold, streakGold = TowerRun.RelicCredit(payout.Gold * marketMult * (relic.RewardMultiplier or 1), streakMult)
		local stones = payout.PromotionStones or 0
		local stolen = relic.OriginalOwnerUserId ~= 0 and relic.OriginalOwnerUserId ~= carrier.UserId

		profile.Currencies.Gems += gems
		profile.Currencies.Gold += gold
		if stones > 0 then
			profile.PitMaterials = profile.PitMaterials or {}
			profile.PitMaterials.PromotionStone = (profile.PitMaterials.PromotionStone or 0) + stones
		end
		TowerRuns.AddRelicPayout(carrier, gold, gems)
		local passXp = if dm.AddPassXp and (gold > 0 or gems > 0 or stones > 0) then dm.AddPassXp(carrier, "RelicBanked") else 0
		-- A relic from the floor the carrier's squad is sent to counts in that squad's ledger (hybrid play).
		Tower.RecordSquadLoot(carrier, relic.FloorId, "Gold", gold)
		Tower.RecordSquadLoot(carrier, relic.FloorId, "Gems", gems)
		Tower.RecordSquadLoot(carrier, relic.FloorId, "Stones", stones)
		Tower.RecordSquadLoot(carrier, relic.FloorId, "PassXp", passXp)
		Tower.RecordSquadLoot(carrier, relic.FloorId, "Relics", 1)
		if gold > 0 or gems > 0 or stones > 0 then
			table.insert(bankedReports, stolen)
		end

		-- Apex Cores / Calamity Heart: Heart news + small chance of a free Legendary Archon
		if spec.BaseTierId == "CALAMITY_HEART" and dm.PostNews then
			dm.PostNews({ Kind = "HEART_BANKED", ActorUserId = carrier.UserId, ActorName = carrier.DisplayName, ItemName = spec.DisplayName })
		end
		if spec.BaseTierId == "CALAMITY_HEART" and math.random() <= HEART_ARCHON_CHANCE then
			local uuid, archon = dm.CreateHeroFromSeed("hero_archon", 1.10)
			profile.Heroes[uuid] = archon
			if dm.PostNews then
				dm.PostNews({ Kind = "ARCHON", ActorUserId = carrier.UserId, ActorName = carrier.DisplayName, ItemName = spec.DisplayName })
			end
		end

		totalGems += gems
		totalGold += gold
		totalStones += stones
		totalStreakGems += streakGems
		totalStreakGold += streakGold

		Tower.BroadcastAt(RelicStateRemote, relic, relic.RelicId, relic.TierId, event, carrier.UserId, 0)
		relic.Carrier = nil
		if relic.Weld then
			relic.Weld:Destroy()
			relic.Weld = nil
		end
		if relic.Part then
			relic.Part:Destroy()
		end
	end

	syncCarrierAttributes(carrier)
	refreshSatchelVisuals(carrier)
	updateMasterMovementAttributes(carrier, os.clock())

	-- Report banking after CarryingRelic attributes are cleared so OnboardingService.Push sees an empty satchel.
	if dm.ReportProgress then
		for _, wasStolen in ipairs(bankedReports) do
			dm.ReportProgress(carrier, "RelicBanked", if wasStolen then "Stolen" else nil)
		end
	end

	local count = #snapshot
	local stoneText = if totalStones > 0
		then string.format(", +%d %s", totalStones, if count == 1 then (if totalStones == 1 then "Promotion Stone" else "Promotion Stones") else (if totalStones == 1 then "Stone" else "Stones"))
		else ""
	local toastText = if count == 1
		then string.format("Extracted %s (100%%): +%d Gems, +%d Gold%s!", singleSpecName, totalGems, totalGold, stoneText)
		else string.format("Banked %d relics: +%d Gems, +%d Gold%s", count, totalGems, totalGold, stoneText)
	dm.SendToast(
		carrier,
		toastText,
		"SUCCESS",
		{
			RelicName = if count == 1 then singleSpecName else string.format("%d relics", count),
			RelicCount = count,
			Gems = totalGems,
			Gold = totalGold,
			StreakGems = totalStreakGems,
			StreakGold = totalStreakGold,
			PromotionStones = totalStones,
			NewRelics = newRelics,
		}
	)
	dm.SyncProfile(carrier)
	return true
end

local function extractAtSanctuary(carrier: Player, floorOnly: boolean?)
	local location = Tower.GetState(carrier)
	if Tower.IsTransitioning(carrier) then return end
	if floorOnly and location.FloorId == 0 then return end
	local satchel = Satchels[carrier]
	if not satchel or #satchel == 0 then return end
	local hum, root = getCharacterParts(carrier)
	if not hum or hum.Health <= 0 or not root then return end
	local top = satchel[#satchel]
	if top.Carrier ~= carrier then return end

	local validPad = false
	local event = "EXTRACT_PRIVATE"
	if location.FloorId > 0 then
		local safety = Tower.GetSafety(location, root.Position)
		validPad = safety.CanBankCargo == true or SanctuaryRules.CanExtractFloor(location, top, safety, Tower.IsTransitioning(carrier), os.clock())
		event = "EXTRACT_SAFE_ZONE"
	else
		for _, plot in PlotsFolder:GetChildren() do
			local pad = plot:FindFirstChild("PrivateExtractionPad")
			if plot:GetAttribute("OwnerUserId") == carrier.UserId and pad and pad:IsA("BasePart") then
				local at = pad.CFrame:PointToObjectSpace(root.Position)
				if math.abs(at.X) <= pad.Size.X / 2 + 2 and math.abs(at.Z) <= pad.Size.Z / 2 + 2 and at.Y >= -2 and at.Y <= 12 then
					validPad = true
					break
				end
			end
		end
	end
	if not validPad then return end
	bankSatchel(carrier, event)
end

function RelicService.StoreCarriedRelic(carrier: Player, location: any?): boolean
	local satchel = Satchels[carrier]
	if not satchel or #satchel == 0 then return false end
	local loc = location or Tower.GetState(carrier)
	local event = if loc and type(loc.FloorId) == "number" and loc.FloorId > 0 then "EXTRACT_SAFE_ZONE" else "EXTRACT_PRIVATE"
	return bankSatchel(carrier, event)
end

function RelicService.ExtractInFloorSafeZone(carrier: Player)
	local _, root = getCharacterParts(carrier)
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

-- Heartbeat for Relic Timers, Prompt Gating & Extraction Pad Detection
local function stepRelics()
	local now = os.clock()
	local checkedCarriers: { [Player]: boolean } = {}

	for _, relic in pairs(ActiveRelics) do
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
			-- Carried relics pause their despawn clock and extract as a stack at sanctuaries or home pads.
			if relic.Prompt then setPromptEnabled(relic.Prompt, false) end
			local carrier = relic.Carrier
			if not checkedCarriers[carrier] then
				checkedCarriers[carrier] = true
				local _, hrp = getCharacterParts(carrier)
				if hrp then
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
	end

	for _, player in ipairs(Players:GetPlayers()) do
		local satchel = Satchels[player]
		if (satchel and #satchel > 0) or (PlayerStunnedUntil[player] and now <= PlayerStunnedUntil[player] + 0.5) then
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
	RelicService.DropCarriedRelic(player, true)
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

Tower.RegisterAdapter("Relic", {
	CaptureCargo = function(player)
		return RelicService.GetCarriedRelic(player)
	end,
	CaptureCargoAll = function(player)
		return RelicService.GetSatchel(player)
	end,
	DropCargo = function(player)
		RelicService.DropCarriedRelic(player, true)
	end,
	StoreCargo = function(player, loc)
		return RelicService.StoreCarriedRelic(player, loc)
	end,
	Pins = function(id, gen)
		for _, relic in pairs(ActiveRelics) do
			if relic.FloorId == id and relic.RoomGeneration == gen then
				return true
			end
		end
		return false
	end,
})
if RunService:IsStudio() then
	RelicService.DebugRelics = function()
		return ActiveRelics, Satchels
	end
end
_G.RelicService = RelicService
