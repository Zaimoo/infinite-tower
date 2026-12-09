--!strict
-- StarterPlayerScripts/Rendering/FacilityLabelController.client.luau
-- Unified world-space title controller for Plot Facilities and Hub Station Plaques:
--   * Plot facilities (Market, Training Grounds, Guard Post, Blacksmith, The Pit, Summoning,
--     God's Blessing) render as world-scaled Gothic Crest Plaques (WorldSignStyle) above each roof:
--     a domain-colored obsidian banner, circular Grimoire icon medallion, and Merriweather title.
--   * Uses BillboardBudgetRules for hysteresis distance tiers + capping expanded owned-plot status
--     cards to the nearest 2 buildings, with smooth CanvasGroup distance fade.
--   * Coordinates Hub Station plaques (RaidBoard, ReforgeSign, GroupChestSign) with distance-based
--     fade budgets (dynamic RaidOpen vs RaidCalm range) and immediate modal hiding via
--     WindowManager.Changed / Store.Changed so world signs never bleed behind open windows.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local InventoryCapacity = require(Shared:WaitForChild("Util"):WaitForChild("InventoryCapacity"))
local StatFormulas = require(Shared:WaitForChild("Util"):WaitForChild("StatFormulas"))
local GuardPostIncome = require(Shared:WaitForChild("Util"):WaitForChild("GuardPostIncome"))
local FortressTree = require(Shared:WaitForChild("Util"):WaitForChild("FortressTree"))
local SummonLuck = require(Shared:WaitForChild("Util"):WaitForChild("SummonLuck"))
local RollLuck = require(Shared:WaitForChild("Util"):WaitForChild("RollLuck"))
local BillboardBudgetRules = require(Shared:WaitForChild("Util"):WaitForChild("BillboardBudgetRules"))
local WorldSignStyle = require(Shared:WaitForChild("Util"):WaitForChild("WorldSignStyle"))
local StatBalance = require(Shared:WaitForChild("Config"):WaitForChild("StatBalance"))
local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))
local HubPresence = require(script.Parent:WaitForChild("HubPresence"))
local WindowManager = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("WindowManager"))
local Store = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Hud"):WaitForChild("Store"))

local LocalPlayer = Players.LocalPlayer
local Tokens = Kit.Tokens
local New = Tokens.New

local FACILITY_BUDGET = WorldSignStyle.Budgets.PlotFacility
local COMPACT_SIZE = UDim2.fromScale(15.0, 3.8)
local FULL_SIZE = UDim2.fromScale(17.4, 5.8)
local ROOF_CLEARANCE = 1.6 -- studs between the roof and the bottom of the plaque
local PROMPT_NAMES = { FacilityHUDPrompt = true, BlacksmithPrompt = true }

local WORKERS: { [string]: { Tag: string, Name: string } } = {
	GuardPost = { Tag = "FACILITY_GUARD_POST", Name = "Adventurer" },
	Market = { Tag = "FACILITY_MARKET", Name = "Merchant" },
	TrainingGrounds = { Tag = "FACILITY_TRAINING", Name = "Trainer" },
	GodsBlessing = { Tag = "FACILITY_GODS_BLESSING", Name = "Acolyte" },
}

local FALLBACK_LIFT = 7.5
local FALLBACK_LIFTS: { [string]: number } = { GodsBlessing = 24 }

local WORLD_BOARD_NAMES: { [string]: boolean } = {
	RaidBoard = true,
	ReforgeSign = true,
	GroupChestSign = true,
}

local folder = New("Folder", { Name = "FacilityLabels" }, LocalPlayer:WaitForChild("PlayerGui"))

type Label = {
	Id: string,
	Prompt: ProximityPrompt,
	Adornee: Instance,
	Billboard: BillboardGui,
	Canvas: CanvasGroup,
	Plaque: Frame,
	HeaderFrame: Frame,
	StatusBand: Frame,
	Bonus: TextLabel,
	Detail: TextLabel,
	Facility: string,
	Owned: boolean,
	Band: BillboardBudgetRules.Band?,
	Expanded: boolean,
	LastBonus: string,
	LastDetail: string,
	LastAlpha: number,
}

local labels: { [ProximityPrompt]: Label } = {}
local worldBoards: { [BillboardGui]: boolean } = {}
local nextLabelId = 0

local function adorneePosition(inst: Instance?): Vector3?
	if not inst or not inst.Parent then
		return nil
	end
	if inst:IsA("Attachment") then
		return inst.WorldPosition
	elseif inst:IsA("BasePart") then
		return inst.Position
	end
	return nil
end

local function describe(prompt: ProximityPrompt): (string?, boolean, Instance?)
	local facility: string? = nil
	local building: Instance? = nil
	local owned = true
	local current: Instance? = prompt
	while current and current.Parent do
		if not facility then
			local attr = current:GetAttribute("Facility")
			if type(attr) == "string" then
				facility = attr
				building = current
			end
		end
		if current.Parent.Name == "WaitingRoomPlots" then
			local ownerId = current:GetAttribute("OwnerUserId")
			owned = ownerId == nil or ownerId == LocalPlayer.UserId
			break
		end
		current = current.Parent
	end
	return facility, owned, building
end

local function roofOffset(adornee: Instance, facility: string?, building: Instance?): Vector3
	local from = adorneePosition(adornee) or Vector3.zero
	if building and building:IsA("Model") then
		local cf, size = building:GetBoundingBox()
		if size.Y > 0.5 then
			local top = cf.Position + Vector3.new(0, size.Y / 2 + ROOF_CLEARANCE, 0)
			return top - from
		end
	end
	return Vector3.new(0, FALLBACK_LIFTS[facility or ""] or FALLBACK_LIFT, 0)
end

local function percent(fraction: number): string
	return string.format("+%.1f%%", fraction * 100)
end

local function statusText(facility: string): (string, string)
	local profile = (_G :: any).CurrentProfile
	if not profile then
		return "", ""
	end
	local worker = WORKERS[facility]
	if worker then
		local data = profile.Facilities and profile.Facilities[facility]
		local level = data and data.Level or 0
		if level <= 0 then
			return "Not built yet", "Unlock in Fortress Tree"
		end
		local perks = FortressTree.PerkBonuses(profile.FortressTree)
		local assigned = data.AssignedHeroUUIDs or {}
		local labor, resting, now = 0, 0, os.time()
		for _, uuid in assigned do
			local hero = profile.Heroes and profile.Heroes[uuid]
			if hero then
				if (hero.ComaUntilTimestamp or 0) > now then
					resting += 1
				else
					labor += StatFormulas.GetEffectiveLabor(hero, worker.Tag)
				end
			end
		end
		local bonus: string
		if facility == "GuardPost" then
			local rate = GuardPostIncome.LocalRate(
				StatFormulas.GetPassiveGoldRate(level, labor, profile.HighestClearedBiomeBoss or 0, perks),
				level,
				profile
			)
			bonus = string.format("+%s Gold/min", StatBalance.Format(math.round(rate)))
		elseif facility == "Market" then
			bonus = percent(StatFormulas.GetMarketLootMultiplier(level, labor, perks) - 1) .. " tower loot"
		elseif facility == "TrainingGrounds" then
			bonus = percent(StatFormulas.GetTrainingCombatMultiplier(level, labor, perks) - 1) .. " ATK & HP"
		else
			bonus = percent(SummonLuck.Luck(level, labor, perks.BlessingLuck)) .. " summon luck"
		end
		local max = StatFormulas.GetFacilityMaxWorkers(facility, level, perks)
		local detail = string.format("Lv.%d · %d/%d %s%s", level, #assigned, max, worker.Name, if max == 1 then "" else "s")
		if resting > 0 then
			detail ..= string.format(" · %d resting", resting)
		elseif #assigned < max then
			detail ..= " · slot free"
		end
		return bonus, detail
	elseif facility == "Blacksmith" then
		local count, cap = InventoryCapacity.ArtifactCount(profile), InventoryCapacity.ArtifactCap(profile.FortressTree)
		local pedestals = FortressTree.ForgePedestals(profile.FortressTree)
		local rollLuck = RollLuck.ForProfile(profile)
		local luckSuffix = if rollLuck > 0 then " · " .. percent(rollLuck) .. " roll luck" else ""
		local detail = if count >= cap
			then "Full · sell or promote to make room"
			else string.format("%d/6 pedestals · Smelt & Roll", pedestals)
		return string.format("%d/%d weapons%s", count, cap, luckSuffix), detail
	elseif facility == "ThePit" then
		local count, cap = InventoryCapacity.HeroCount(profile), InventoryCapacity.HeroCap(profile.FortressTree)
		return "Synthesis · Promotion", string.format("%d/%d heroes", count, cap)
	elseif facility == "Summoning" then
		local gems = profile.Currencies and profile.Currencies.Gems or 0
		local luck = SummonLuck.ForProfile(profile)
		return string.format("%s Gems", StatBalance.Format(gems)), if luck > 0 then percent(luck) .. " summon luck" else "Summon Heroes"
	end
	return "", ""
end

local function applyExpandedLayout(label: Label, expanded: boolean)
	if label.Expanded == expanded then
		return
	end
	label.Expanded = expanded
	local hasStats = expanded and label.Owned and (label.LastBonus ~= "" or label.LastDetail ~= "")
	label.Billboard.Size = if hasStats then FULL_SIZE else COMPACT_SIZE
	label.HeaderFrame.Position = if hasStats then UDim2.fromScale(0.03, 0.08) else UDim2.fromScale(0.03, 0.12)
	label.HeaderFrame.Size = if hasStats then UDim2.fromScale(0.94, 0.44) else UDim2.fromScale(0.94, 0.78)
	label.StatusBand.Visible = hasStats
end

local function build(prompt: ProximityPrompt)
	if labels[prompt] then
		return
	end
	local adornee = prompt.Parent
	if not adornee or not (adornee:IsA("BasePart") or adornee:IsA("Attachment")) then
		return
	end
	local facility, owned, building = describe(prompt)
	local themeKey = facility or "Landmark"
	local theme = WorldSignStyle.GetTheme(themeKey)
	local offsetAttr = prompt:GetAttribute("BillboardStudsOffset")
		or prompt:GetAttribute("BillboardOffset")
		or adornee:GetAttribute("BillboardStudsOffset")
		or adornee:GetAttribute("BillboardOffset")
	local offset = if typeof(offsetAttr) == "Vector3" then offsetAttr else roofOffset(adornee, facility, building)
	local displayTitle = string.upper(if prompt.ObjectText ~= "" then prompt.ObjectText else (facility or "Facility"))

	local billboard: BillboardGui = New("BillboardGui", {
		Name = "FacilityLabel_" .. (facility or prompt.ObjectText),
		Adornee = adornee,
		Size = COMPACT_SIZE,
		SizeOffset = Vector2.new(0, 0.5),
		StudsOffsetWorldSpace = offset,
		MaxDistance = FACILITY_BUDGET.MaxDistance + 6,
		AlwaysOnTop = false,
		LightInfluence = 0,
		ClipsDescendants = false,
		ResetOnSpawn = false,
	}, folder)
	billboard:SetAttribute("WorldSignPlaque", true)
	billboard:SetAttribute("WorldSignTheme", themeKey)

	local canvas: CanvasGroup = New("CanvasGroup", {
		Name = "SignCanvas",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		GroupTransparency = 0,
	}, billboard)

	local plaque: Frame = New("Frame", {
		Name = "Plaque",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.95, 0.90),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0.20,
		BorderSizePixel = 0,
		ClipsDescendants = true,
	}, canvas)
	New("UICorner", { CornerRadius = UDim.new(0.28, 0) }, plaque)
	New("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new(theme.BgTop, theme.BgBottom),
	}, plaque)
	New("UIStroke", {
		Name = "AccentRail",
		Color = theme.Accent,
		Thickness = 3.2,
		Transparency = 0.08,
		LineJoinMode = Enum.LineJoinMode.Round,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, plaque)

	-- Clean top accent strip
	New("Frame", {
		Name = "CrownBar",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.new(1, 0, 0.08, 0),
		BackgroundColor3 = theme.Accent,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, plaque)

	-- Header block: big, bold, clean FredokaOne facility title (no tiny kicker or gothic filigree)
	local headerFrame: Frame = New("Frame", {
		Name = "Header",
		BackgroundTransparency = 1,
		Position = UDim2.fromScale(0.03, 0.12),
		Size = UDim2.fromScale(0.94, 0.78),
		ClipsDescendants = true,
		ZIndex = 3,
	}, plaque)

	local title: TextLabel = New("TextLabel", {
		Name = "Title",
		BackgroundTransparency = 1,
		Position = UDim2.fromScale(0.02, 0.04),
		Size = UDim2.fromScale(0.96, 0.92),
		FontFace = WorldSignStyle.Fonts.Title,
		Text = displayTitle,
		TextColor3 = Color3.new(1, 1, 1),
		TextScaled = true,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
	}, headerFrame)
	title:SetAttribute("Grimoire", true)
	title:SetAttribute("KeepFont", true)
	WorldSignStyle.ApplyTextOutline(title, 3.0, 0.02)
	New("UIGradient", { Rotation = 90, Color = ColorSequence.new(theme.TitleTop, theme.TitleBottom) }, title)

	-- Collapsible Status Panel (owned plot, Nearby band only — large, clean two-line summary)
	local statusBand: Frame = New("Frame", {
		Name = "StatusBand",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.95),
		Size = UDim2.fromScale(0.94, 0.44),
		BackgroundColor3 = Color3.fromRGB(8, 12, 22),
		BackgroundTransparency = 0.50,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Visible = false,
		ZIndex = 3,
	}, plaque)
	New("UICorner", { CornerRadius = UDim.new(0.28, 0) }, statusBand)

	local bonus: TextLabel = New("TextLabel", {
		Name = "Bonus",
		BackgroundTransparency = 1,
		Position = UDim2.fromScale(0.03, 0.04),
		Size = UDim2.fromScale(0.94, 0.52),
		FontFace = WorldSignStyle.Fonts.Number,
		Text = "",
		TextColor3 = Color3.fromRGB(255, 228, 118),
		TextScaled = true,
		TextWrapped = true,
		ZIndex = 4,
	}, statusBand)
	bonus:SetAttribute("Grimoire", true)
	bonus:SetAttribute("KeepFont", true)
	WorldSignStyle.ApplyTextOutline(bonus, 2.2, 0.06)

	local detail: TextLabel = New("TextLabel", {
		Name = "Detail",
		BackgroundTransparency = 1,
		Position = UDim2.fromScale(0.03, 0.54),
		Size = UDim2.fromScale(0.94, 0.42),
		FontFace = WorldSignStyle.Fonts.Subtitle,
		Text = "",
		TextColor3 = theme.SubText,
		TextScaled = true,
		TextWrapped = true,
		ZIndex = 4,
	}, statusBand)
	detail:SetAttribute("Grimoire", true)
	detail:SetAttribute("KeepFont", true)
	WorldSignStyle.ApplyTextOutline(detail, 1.8, 0.12)

	nextLabelId += 1
	labels[prompt] = {
		Id = "Facility_" .. tostring(nextLabelId),
		Prompt = prompt,
		Adornee = adornee,
		Billboard = billboard,
		Canvas = canvas,
		Plaque = plaque,
		HeaderFrame = headerFrame,
		StatusBand = statusBand,
		Bonus = bonus,
		Detail = detail,
		Facility = facility or "",
		Owned = owned,
		Band = nil,
		Expanded = false,
		LastBonus = "",
		LastDetail = "",
		LastAlpha = 0,
	}

	local function drop()
		local entry = labels[prompt]
		if entry then
			entry.Billboard:Destroy()
		end
		labels[prompt] = nil
	end
	prompt.Destroying:Connect(drop)
	prompt.AncestryChanged:Connect(function()
		if not prompt:IsDescendantOf(Workspace) then
			drop()
		end
	end)
end

local function considerPrompt(inst: Instance)
	if inst:IsA("ProximityPrompt") and PROMPT_NAMES[inst.Name] then
		task.defer(build, inst)
	end
end

local function registerWorldBoard(inst: Instance)
	if inst:IsA("BillboardGui") and WORLD_BOARD_NAMES[inst.Name] then
		worldBoards[inst] = true
		inst.Destroying:Connect(function()
			worldBoards[inst] = nil
		end)
	end
end

task.spawn(function()
	local plots = Workspace:WaitForChild("WaitingRoomPlots")
	for _, d in plots:GetDescendants() do
		considerPrompt(d)
		registerWorldBoard(d)
	end
	plots.DescendantAdded:Connect(function(d)
		considerPrompt(d)
		registerWorldBoard(d)
	end)
end)

local function watchHubStation(inst: Instance)
	if inst.Name == "RaidPortal" or inst.Name == "ReforgeStation" or string.sub(inst.Name, 1, 17) == "GroupChestStation" then
		for _, d in inst:GetDescendants() do
			registerWorldBoard(d)
		end
		inst.DescendantAdded:Connect(registerWorldBoard)
	end
end

for _, child in Workspace:GetChildren() do
	watchHubStation(child)
end
Workspace.ChildAdded:Connect(watchHubStation)

local function isModalOpen(): boolean
	return Store.ModalFocus == true
		or WindowManager.IsAnyOpen()
		or ((_G :: any).IsAnyMasterModalOpen ~= nil and (_G :: any).IsAnyMasterModalOpen() == true)
end

local lastModal: boolean? = nil
-- Nameplates this controller hid for the modal. Only these come back when it closes, so a plate its
-- owner had disabled (a dead unit, a hidden label) is not switched back on.
local hiddenPlates: { [BillboardGui]: true } = {}
local function syncModalVisibility()
	local modalOpen = isModalOpen()
	if modalOpen == lastModal then
		return
	end
	lastModal = modalOpen
	if modalOpen then
		for _, plate in CollectionService:GetTagged("UnitNameplate") do
			if plate:IsA("BillboardGui") and plate.Enabled then
				plate.Enabled = false
				hiddenPlates[plate] = true
			end
		end
	else
		for plate in hiddenPlates do
			if plate.Parent then
				plate.Enabled = true
			end
		end
		table.clear(hiddenPlates)
	end
	for _, label in labels do
		label.Billboard.Enabled = not modalOpen
	end
	for board in worldBoards do
		if board.Parent then
			board.Enabled = not modalOpen
		else
			worldBoards[board] = nil
		end
	end
end

WindowManager.Changed:Connect(syncModalVisibility)
Store.Changed:Connect(syncModalVisibility)
syncModalVisibility()

local function focusPosition(): Vector3?
	local char = LocalPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") then
		return hrp.Position
	end
	local cam = Workspace.CurrentCamera
	return if cam then cam.CFrame.Position else nil
end

local function boardBudget(board: BillboardGui): WorldSignStyle.DistanceBudget
	if board.Name == "RaidBoard" then
		local phase = ReplicatedStorage:GetAttribute("RaidPhase")
		if phase == "WARNING" or phase == "ACTIVE" then
			return WorldSignStyle.Budgets.RaidOpen
		end
		return WorldSignStyle.Budgets.RaidCalm
	elseif board.Name == "ReforgeSign" then
		return WorldSignStyle.Budgets.Reforge
	end
	return WorldSignStyle.Budgets.GroupChest
end

local function stepDistanceFades()
	if lastModal then
		return
	end
	local origin = focusPosition()
	if not origin then
		return
	end

	-- 1. Hub & GroupChest station plaques: smooth CanvasGroup distance fade
	for board in worldBoards do
		if not board.Parent then
			worldBoards[board] = nil
			continue
		end
		local pos = adorneePosition(board.Adornee or board.Parent)
		if not pos then
			continue
		end
		local budget = boardBudget(board)
		local dist = (pos - origin).Magnitude
		local alpha = WorldSignStyle.DistanceTransparency(dist, budget.FadeStart, budget.MaxDistance)
		local visible = alpha < 0.98
		if board.Enabled ~= visible then
			board.Enabled = visible
		end
		local canvas = board:FindFirstChild("SignCanvas")
		if canvas and canvas:IsA("CanvasGroup") then
			if math.abs(canvas.GroupTransparency - alpha) > 0.015 then
				canvas.GroupTransparency = alpha
			end
		end
		-- Ensure RaidBoard hides its StatusBand when status text is empty
		if board.Name == "RaidBoard" then
			local statusBand = board:FindFirstChild("StatusBand", true)
			local statusLbl = board:FindFirstChild("Status", true)
			if statusBand and statusBand:IsA("Frame") and statusLbl and statusLbl:IsA("TextLabel") then
				statusBand.Visible = statusLbl.Text ~= ""
			end
		end
	end

	-- 2. Plot facility plaques: hysteresis distance tiers + max-2 expanded budget + smooth fade
	local candidates: { BillboardBudgetRules.Candidate } = {}
	local byId: { [string]: Label } = {}
	for _, label in labels do
		local pos = adorneePosition(label.Adornee)
		if not pos then
			continue
		end
		local dist = (pos - origin).Magnitude
		local band = BillboardBudgetRules.ResolveBand(
			dist,
			label.Band,
			FACILITY_BUDGET.MaxDistance,
			FACILITY_BUDGET.CompactThreshold,
			BillboardBudgetRules.HYSTERESIS
		)
		label.Band = band
		local alpha = WorldSignStyle.DistanceTransparency(dist, FACILITY_BUDGET.FadeStart, FACILITY_BUDGET.MaxDistance)
		if math.abs(alpha - label.LastAlpha) > 0.015 then
			label.LastAlpha = alpha
			label.Canvas.GroupTransparency = alpha
		end
		table.insert(candidates, {
			Id = label.Id,
			Distance = dist,
			Priority = if label.Owned then 1 else 0,
			Band = band,
		})
		byId[label.Id] = label
	end

	local modes = BillboardBudgetRules.AssignModes(candidates, BillboardBudgetRules.MAX_EXPANDED_NONCRITICAL)
	for id, label in byId do
		local mode = modes[id] or "Hidden"
		local show = mode ~= "Hidden" and label.LastAlpha < 0.98
		if label.Billboard.Enabled ~= show then
			label.Billboard.Enabled = show
		end
		if show then
			applyExpandedLayout(label, mode == "Full")
		end
	end
end

-- Distance fade ticks at ~8 Hz (smooth and lightweight)
local fadeAccum = 0
RunService.Heartbeat:Connect(function(dt: number)
	if HubPresence.InTower() then return end -- plot labels are hub-only
	fadeAccum += dt
	if fadeAccum >= 0.12 then
		fadeAccum = 0
		stepDistanceFades()
	end
end)

-- Live profile status text refresh (1 Hz)
task.spawn(function()
	while true do
		task.wait(1.0)
		syncModalVisibility()
		if lastModal then
			continue
		end
		for _, label in labels do
			if label.Owned then
				local bonus, detail = statusText(label.Facility)
				if bonus ~= label.LastBonus or detail ~= label.LastDetail then
					label.Bonus.Text = bonus
					label.Bonus.Visible = bonus ~= ""
					label.Detail.Text = detail
					label.Detail.Visible = detail ~= ""
					label.LastBonus = bonus
					label.LastDetail = detail
					if label.Expanded then
						local hasStats = bonus ~= "" or detail ~= ""
						label.Billboard.Size = if hasStats then FULL_SIZE else COMPACT_SIZE
						label.StatusBand.Visible = hasStats
					end
				end
			end
		end
	end
end)
