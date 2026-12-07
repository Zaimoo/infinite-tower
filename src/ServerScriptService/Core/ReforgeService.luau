--!strict
-- ServerScriptService/Core/ReforgeService.luau
-- Server owner of the Weapon Reforge (GDD §7.6): the Runesmith's Anvil on the Cloister Commons, its remote,
-- and the random rolls. The rules are pure (Shared/Util/ReforgeRules).
--
-- Remote (ReplicatedStorage.Remotes.ReforgeRemotes):
--   ReforgeRequest (RemoteFunction):
--     ("ROLL", artifactUUID)
--     ("CHOOSE", artifactUUID, "NEW" | "OLD")
--     ("AUTO_CONFIG", { MinGrade?, Enchantment? })       -- requires ReforgeAutoRoll GamePass
--     ("AUTO_START", artifactUUID, { MinGrade?, Enchantment? }?) -- requires ReforgeAutoRoll GamePass
--     ("AUTO_STOP")
--   Returns { Ok, Message, Enchantment? }. The new balance, enchantment and pending roll reach the client in the profile sync.
-- The station's ProximityPrompt (ReforgeConfig.PromptName) only opens the client window; every action goes
-- through the remote and is validated here.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config.ReforgeConfig)
local HubLayout = require(ReplicatedStorage.Shared.Config.HubLayout)
local ShopConfig = require(ReplicatedStorage.Shared.Config.ShopConfig)
local Rules = require(ReplicatedStorage.Shared.Util.ReforgeRules)
local WorldSignStyle = require(ReplicatedStorage.Shared.Util.WorldSignStyle)
local RunesmithMeshHydrator = require(ReplicatedStorage.Assets.RunesmithMeshHydrator)

export type Dependencies = {
	GetProfile: (Player) -> any,
	-- Sync that refreshes the deployed heroes' stats (an enchantment changes ATK, HP or attack speed).
	SyncProfile: (Player) -> (),
	SendToast: ((Player, string, string?) -> ())?,
	ReportOnboarding: ((Player, string) -> ())?, -- the guide's Reforge lesson
}

type AutoRollEntry = {
	UUID: string,
	NextRollAt: number,
}

local MAX_AUTOROLL_STATION_DIST = 48
local AUTO_POLL_SECONDS = 0.08

local ReforgeService = {}
local deps: Dependencies? = nil
local rng = Random.new()
local recentRequests: { [Player]: { number } } = {}
local autoRollState: { [Player]: AutoRollEntry } = {}
local lastPassRecheck: { [Player]: number } = {}

local function ownsAutoRollPass(player: Player): boolean
	local pass = ShopConfig.Passes and ShopConfig.Passes.ReforgeAutoRoll
	local attr = if pass then pass.Attribute else "OwnsReforgeAutoRoll"
	if player:GetAttribute(attr) == true then
		return true
	end
	if pass and pass.GamePassId ~= 0 and os.clock() - (lastPassRecheck[player] or 0) >= 10 then
		lastPassRecheck[player] = os.clock()
		local ok, owns = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, player.UserId, pass.GamePassId)
		if ok and owns == true and player.Parent == Players then
			player:SetAttribute(attr, true)
			return true
		end
	end
	return false
end

local function setAutoRoll(player: Player, uuid: string?)
	if uuid then
		autoRollState[player] = { UUID = uuid, NextRollAt = 0 }
		if player.Parent == Players then
			player:SetAttribute("ReforgeAutoRollActive", true)
			player:SetAttribute("ReforgeAutoRollUUID", uuid)
		end
	else
		autoRollState[player] = nil
		if player.Parent == Players then
			player:SetAttribute("ReforgeAutoRollActive", false)
			player:SetAttribute("ReforgeAutoRollUUID", "")
		end
	end
end

local function isNearStation(player: Player): boolean
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not (hrp and hrp:IsA("BasePart")) then
		return false
	end
	local origin = HubLayout.ReforgeStationCFrame().Position
	local delta = hrp.Position - origin
	return Vector2.new(delta.X, delta.Z).Magnitude <= MAX_AUTOROLL_STATION_DIST and math.abs(delta.Y) <= 36
end

local function allowRequest(player: Player): boolean
	local now = os.clock()
	local kept = {}
	for _, t in recentRequests[player] or {} do
		if now - t < 1 then table.insert(kept, t) end
	end
	local allowed = #kept < Config.MaxRequestsPerSecond
	if allowed then table.insert(kept, now) end
	recentRequests[player] = kept
	return allowed
end

-- Adds profile.Reforge (old saves) and drops damaged enchantments. Run on load.
function ReforgeService.EnsureState(profile: any)
	Rules.EnsureState(profile)
end

local function applyAutoFilter(profile: any, payload: any): (boolean, string?)
	if type(payload) ~= "table" then return false, "Invalid filter." end
	Rules.EnsureState(profile)
	local state = profile.Reforge
	local cleanGrade, cleanEnchantment = Rules.SanitizeAutoFilter(payload.MinGrade, payload.Enchantment)
	if payload.MinGrade ~= nil and cleanGrade == nil then return false, "Invalid target grade." end
	if payload.Enchantment ~= nil and cleanEnchantment == nil then return false, "Invalid target enchantment." end
	if cleanGrade then state.AutoMinGrade = cleanGrade end
	if cleanEnchantment then state.AutoEnchantment = cleanEnchantment end
	return true, nil
end

local function handle(player: Player, action: any, uuid: any, choice: any): any
	local d = deps
	local profile = d and d.GetProfile(player)
	if not d or not profile then return { Ok = false, Message = "Your save is still loading." } end
	if action == "AUTO_STOP" then
		setAutoRoll(player, nil)
		return { Ok = true, Message = "Auto-Reforge stopped." }
	end
	if not allowRequest(player) then return { Ok = false, Message = "Slow down." } end

	if action == "AUTO_CONFIG" then
		if not ownsAutoRollPass(player) then
			setAutoRoll(player, nil)
			return { Ok = false, Message = "Requires the Reforge Auto-Roll GamePass." }
		end
		local ok, err = applyAutoFilter(profile, uuid)
		if not ok then return { Ok = false, Message = err or "Invalid filter." } end
		d.SyncProfile(player)
		return { Ok = true, Message = "Auto-Reforge target updated." }
	end

	if type(uuid) ~= "string" or #uuid == 0 or #uuid > 64 then return { Ok = false, Message = "Choose a weapon." } end

	if action == "AUTO_START" then
		if not ownsAutoRollPass(player) then
			setAutoRoll(player, nil)
			return { Ok = false, Message = "Requires the Reforge Auto-Roll GamePass." }
		end
		Rules.EnsureState(profile)
		if choice ~= nil then
			local ok, err = applyAutoFilter(profile, choice)
			if not ok then return { Ok = false, Message = err or "Invalid filter." } end
		end
		local artifact = profile.Artifacts and profile.Artifacts[uuid]
		if type(artifact) ~= "table" then return { Ok = false, Message = "That weapon is not in your Backpack." } end
		local state = profile.Reforge
		local pending = state.Pending
		if pending and pending.UUID ~= uuid then
			local other = profile.Artifacts[pending.UUID]
			local otherName = if other and type(other.DisplayName) == "string" then other.DisplayName else "another weapon"
			return { Ok = false, Message = string.format("Keep or discard your last roll on %s first.", otherName) }
		end
		if pending and pending.UUID == uuid and Rules.MatchesAutoTarget(pending.Enchantment, state.AutoMinGrade, state.AutoEnchantment) then
			return { Ok = false, Message = "Pending roll already matches your target." }
		end
		local cost = Rules.Cost(artifact)
		local gold = if type(profile.Currencies) == "table" and type(profile.Currencies.Gold) == "number" then profile.Currencies.Gold else 0
		if gold < cost then
			return { Ok = false, Message = "Not enough Gold." }
		end
		if not isNearStation(player) then
			return { Ok = false, Message = "Stand near the Runesmith's Anvil to Auto-Reforge." }
		end
		setAutoRoll(player, uuid)
		d.SyncProfile(player)
		return { Ok = true, Message = "Auto-Reforge running..." }
	elseif action == "ROLL" then
		if autoRollState[player] then setAutoRoll(player, nil) end
		local ok, message, enchantment = Rules.Roll(profile, uuid, rng:NextNumber(), rng:NextNumber())
		if ok then
			d.SyncProfile(player)
			if d.ReportOnboarding then d.ReportOnboarding(player, "ArtifactReforged") end
		end
		return { Ok = ok, Message = message, Enchantment = enchantment }
	elseif action == "CHOOSE" then
		if autoRollState[player] then setAutoRoll(player, nil) end
		if choice ~= "NEW" and choice ~= "OLD" then return { Ok = false, Message = "Invalid choice." } end
		local ok, message = Rules.Choose(profile, uuid, choice == "NEW")
		d.SyncProfile(player) -- a refused choice may still have cleared a stale pending roll
		return { Ok = ok, Message = message }
	end
	return { Ok = false, Message = "Unknown request." }
end

--------------------------------------------------------------------------------------------------------
-- The station: Blender-authored Runesmith Sanctuary built at HubLayout.ReforgeStationCFrame()
-- (chasm rim, mossy-stone & iron-lattice arch bridge, elevated floating platform, concentric
-- rune rings + chains, and the Runesmith's Anvil), paired with smooth walkable colliders.
--------------------------------------------------------------------------------------------------------
local RUNE = Color3.fromRGB(255, 148, 32)
local GOLD_GLOW = Color3.fromRGB(255, 210, 100)
local ARCANE_BLUE = Color3.fromRGB(80, 200, 255)

local HOLE_RADIUS = 36.0
local PLAT_RADIUS = 16.0
local PLAT_TOP_Y = 5.40
local BRIDGE_Z_HUB_END = -42.5
local BRIDGE_Z_HUB_PIER = -37.8
local BRIDGE_Z_PLAT_PIER = -14.8
local BRIDGE_Z_PLAT_END = -11.6
local BRIDGE_HALF_W = 3.60

local function bridgeDeckY(z: number): number
	if z <= BRIDGE_Z_HUB_PIER then
		local tIn = math.clamp((z - BRIDGE_Z_HUB_END) / (BRIDGE_Z_HUB_PIER - BRIDGE_Z_HUB_END), 0, 1)
		return 0.08 + 1.07 * tIn
	end
	if z >= BRIDGE_Z_PLAT_PIER then
		return PLAT_TOP_Y
	end
	local t = (z - BRIDGE_Z_HUB_PIER) / (BRIDGE_Z_PLAT_PIER - BRIDGE_Z_HUB_PIER)
	return 1.15 + (PLAT_TOP_Y - 1.15) * t + 1.65 * math.sin(math.pi * t)
end

local function part(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.Anchored = true
	p.CanCollide = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if shape then p.Shape = shape end
	p.Parent = parent
	return p
end

local function collider(parent: Instance, name: string, size: Vector3, cf: CFrame, shape: Enum.PartType?): Part
	local p = part(parent, name, size, cf, Color3.new(0.5, 0.5, 0.5), Enum.Material.SmoothPlastic, shape)
	p.Transparency = 1
	p.CastShadow = false
	return p
end

local function decor(p: Part): Part
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Massless = true
	return p
end

function ReforgeService.BuildStation(parent: Instance): (Model, ProximityPrompt)
	local old = parent:FindFirstChild("ReforgeStation")
	if old then old:Destroy() end
	local s = HubLayout.ReforgeStation.Scale
	local origin = HubLayout.ReforgeStationCFrame()
	local model = Instance.new("Model")
	model.Name = "ReforgeStation"
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic -- the prompt and its effects arrive together

	-- 1. Visual Blender sanctuary meshes (imported MeshParts -> MeshId -> EditableMesh fallback)
	local visualFolder = Instance.new("Folder")
	visualFolder.Name = "SanctuaryMeshes"
	visualFolder.Parent = model
	RunesmithMeshHydrator.BuildSanctuary(visualFolder, origin, s)

	-- 2. Smooth walkable & safety colliders matching the Blender geometry
	local colFolder = Instance.new("Folder")
	colFolder.Name = "SanctuaryColliders"
	colFolder.Parent = model

	local upright = CFrame.Angles(0, 0, math.rad(90))
	local deckHeight = 1.6 * s
	collider(colFolder, "PlatformDeckCollider", Vector3.new(deckHeight, PLAT_RADIUS * 2 * s, PLAT_RADIUS * 2 * s), origin * CFrame.new(0, (PLAT_TOP_Y - 0.8) * s, 0) * upright, Enum.PartType.Cylinder)
	collider(colFolder, "AnvilCollider", Vector3.new(6.8 * s, 4.4 * s, 4.6 * s), origin * CFrame.new(-0.3 * s, (PLAT_TOP_Y + 2.2) * s, 0))

	local bridgeSteps = 22
	for i = 1, bridgeSteps do
		local z0 = BRIDGE_Z_HUB_END + (BRIDGE_Z_PLAT_END - BRIDGE_Z_HUB_END) * ((i - 1) / bridgeSteps)
		local z1 = BRIDGE_Z_HUB_END + (BRIDGE_Z_PLAT_END - BRIDGE_Z_HUB_END) * (i / bridgeSteps)
		local y0, y1 = bridgeDeckY(z0), bridgeDeckY(z1)
		local dz, dy = z1 - z0, y1 - y0
		local segLen = math.sqrt(dz * dz + dy * dy) + 0.16
		local pitch = math.atan2(dy, dz)
		local deckCf = origin * CFrame.new(0, ((y0 + y1) * 0.5 - 0.36) * s, ((z0 + z1) * 0.5) * s) * CFrame.Angles(-pitch, 0, 0)
		collider(colFolder, "BridgeRampCollider_" .. i, Vector3.new(BRIDGE_HALF_W * 2 * s, 0.72 * s, segLen * s), deckCf)
		for _, side in { -1, 1 } do
			collider(colFolder, "BridgeRailCollider_" .. i .. "_" .. (if side < 0 then "L" else "R"), Vector3.new(0.7 * s, 3.8 * s, segLen * s), deckCf * CFrame.new(side * (BRIDGE_HALF_W + 0.35) * s, 2.0 * s, 0))
		end
	end

	-- Ring of chasm wall colliders around the R = 36 hole (leaving the -Z bridge throat open)
	local rimSegments = 24
	local rimStepAngle = math.tau / rimSegments
	local rimChord = 2 * HOLE_RADIUS * math.tan(rimStepAngle * 0.5) + 1.2
	for i = 0, rimSegments - 1 do
		local ang = i * rimStepAngle
		local rx = math.sin(ang) * (HOLE_RADIUS + 0.5)
		local rz = -math.cos(ang) * (HOLE_RADIUS + 0.5)
		if not (rz < -HOLE_RADIUS * 0.72 and math.abs(rx) < 4.5) then
			local wallCf = CFrame.lookAt((origin * CFrame.new(rx * s, -10.5 * s, rz * s)).Position, (origin * CFrame.new(0, -10.5 * s, 0)).Position)
			collider(colFolder, "ChasmWallCollider_" .. i, Vector3.new(rimChord * s, 21 * s, 1.6 * s), wallCf)
		end
	end

	-- 3. Ambient forge & arcane rune lights + anvil molten ember particles
	local forgeAnchor = decor(part(model, "ForgeEmberAnchor", Vector3.new(1.5 * s, 0.5 * s, 1.5 * s), origin * CFrame.new(0, (PLAT_TOP_Y + 2.0) * s, -1.6 * s), RUNE, Enum.Material.SmoothPlastic))
	forgeAnchor.Transparency = 1
	local forgeLight = Instance.new("PointLight")
	forgeLight.Color = RUNE
	forgeLight.Range = 24 * s
	forgeLight.Brightness = 1.8
	forgeLight.Shadows = false
	forgeLight.Parent = forgeAnchor

	local embers = Instance.new("ParticleEmitter")
	embers.Name = "AnvilForgeEmbers"
	embers.Texture = "rbxassetid://243660364"
	embers.Color = ColorSequence.new(GOLD_GLOW, RUNE)
	embers.LightEmission = 1
	embers.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.18 * s),
		NumberSequenceKeypoint.new(0.6, 0.12 * s),
		NumberSequenceKeypoint.new(1, 0),
	})
	embers.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.1),
		NumberSequenceKeypoint.new(1, 1),
	})
	embers.Lifetime = NumberRange.new(1.0, 2.2)
	embers.Rate = 10
	embers.Speed = NumberRange.new(1.2, 3.0)
	embers.SpreadAngle = Vector2.new(45, 45)
	embers.Acceleration = Vector3.new(0, 2.2, 0)
	embers.Parent = forgeAnchor

	local ringAnchor = decor(part(model, "RingGlowAnchor", Vector3.new(1, 1, 1), origin * CFrame.new(0, 26.8 * s, 0), ARCANE_BLUE, Enum.Material.SmoothPlastic))
	ringAnchor.Transparency = 1
	local ringLight = Instance.new("PointLight")
	ringLight.Color = ARCANE_BLUE
	ringLight.Range = 42 * s
	ringLight.Brightness = 1.6
	ringLight.Shadows = false
	ringLight.Parent = ringAnchor

	-- 4. Invisible trigger with the [F] prompt and floating sign over the elevated anvil
	local trigger = decor(part(model, "ReforgeTrigger", Vector3.new(9 * s, 6 * s, 9 * s), origin * CFrame.new(0, (PLAT_TOP_Y + 3.2) * s, 0), RUNE, Enum.Material.SmoothPlastic))
	trigger.Transparency = 1
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = Config.PromptName
	prompt.ActionText = "Reforge"
	prompt.ObjectText = "Runesmith's Anvil"
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.MaxActivationDistance = 16
	prompt.RequiresLineOfSight = false
	prompt.Parent = trigger

	local anchor = Instance.new("Attachment")
	anchor.Name = "SignAnchor"
	anchor.Position = Vector3.new(0, 35.5 * s, 0)
	anchor.Parent = trigger

	WorldSignStyle.BuildBillboardPlaque({
		Name = "ReforgeSign",
		Adornee = anchor,
		Parent = trigger,
		Theme = "Reforge",
		Kicker = "",
		Title = "RUNESMITH'S ANVIL",
		Subtitle = "Reforge & Enchant",
		StudsWidth = 22.0 * s,
		StudsHeight = 6.0 * s,
		MaxDistance = WorldSignStyle.Budgets.Reforge.MaxDistance,
		TitleName = "Title",
		SubtitleName = "Subtitle",
	})

	model.PrimaryPart = trigger
	model.Parent = parent
	return model, prompt
end

function ReforgeService.Forget(player: Player)
	recentRequests[player] = nil
	lastPassRecheck[player] = nil
	setAutoRoll(player, nil)
end

function ReforgeService.Init(dependencies: Dependencies)
	deps = dependencies

	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local folder = remotes:FindFirstChild("ReforgeRemotes")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "ReforgeRemotes"
		folder.Parent = remotes
	end
	local request = folder:FindFirstChild("ReforgeRequest") :: RemoteFunction?
	if not request then
		request = Instance.new("RemoteFunction")
		request.Name = "ReforgeRequest"
		request.Parent = folder
	end
	;(request :: RemoteFunction).OnServerInvoke = handle

	Players.PlayerRemoving:Connect(ReforgeService.Forget)
	-- Async: the station's mesh loads yield, and Init runs before DataManager connects PlayerAdded.
	task.spawn(ReforgeService.BuildStation, Workspace)

	-- Server-paced Auto-Reforge loop (gated by ShopConfig.Passes.ReforgeAutoRoll).
	task.spawn(function()
		while true do
			task.wait(AUTO_POLL_SECONDS)
			local d = deps
			if not d then continue end
			local now = os.clock()
			local activePlayers = {}
			for player in pairs(autoRollState) do
				table.insert(activePlayers, player)
			end
			for _, player in activePlayers do
				local entry = autoRollState[player]
				if not entry then continue end
				if player.Parent ~= Players or not ownsAutoRollPass(player) then
					setAutoRoll(player, nil)
					continue
				end
				if now < entry.NextRollAt then
					continue
				end
				if not isNearStation(player) then
					setAutoRoll(player, nil)
					if d.SendToast then
						d.SendToast(player, "Auto-Reforge paused|Stepped away from the Runesmith's Anvil", "INFO")
					end
					continue
				end
				local profile = d.GetProfile(player)
				if not profile then
					setAutoRoll(player, nil)
					continue
				end
				Rules.EnsureState(profile)
				local ok, message, enchantment = Rules.Roll(profile, entry.UUID, rng:NextNumber(), rng:NextNumber())
				if not ok then
					setAutoRoll(player, nil)
					d.SyncProfile(player)
					if d.SendToast then
						d.SendToast(player, "Auto-Reforge stopped|" .. tostring(message or "Cannot roll"), "WARN")
					end
					continue
				end
				if d.ReportOnboarding then
					d.ReportOnboarding(player, "ArtifactReforged")
				end
				local state = profile.Reforge
				local matched = Rules.MatchesAutoTarget(enchantment, state.AutoMinGrade, state.AutoEnchantment)
				if matched then
					setAutoRoll(player, nil)
					d.SyncProfile(player)
					if d.SendToast then
						d.SendToast(player, "Target Rolled!|" .. Rules.Describe(enchantment), "SUCCESS")
					end
				else
					entry.NextRollAt = now + Config.AutoRollInterval
					d.SyncProfile(player)
				end
			end
		end
	end)
end

return ReforgeService
