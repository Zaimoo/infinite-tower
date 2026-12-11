--!strict
-- Places the Moonbridge Gardens FBX on the existing walkable hub ground and seats its original light fixtures.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local config = ReplicatedStorage.Shared.Config
local HubLayout = require(config.HubLayout)
local lamps = require(config.MoonbridgeGardenLamps)
local surface = require(config.MoonbridgeGardenSurface)
local fixtures = require(script.Parent.MoonbridgeGardenFixtures)
local LanternSpawner = require(script.Parent.GothicLanternSpawner)

local MoonbridgeGardens = {}
local NAME = "MoonbridgeGardensPaths"

local function importedPath(): MeshPart?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local library = assets and assets:FindFirstChild("Environment")
	local entry = library and library:FindFirstChild(NAME)
	if not entry then
		return nil
	end
	local mesh: MeshPart? = nil
	if entry:IsA("MeshPart") then
		mesh = entry
	else
		for _, part in entry:GetDescendants() do
			if part:IsA("MeshPart") then
				if mesh then
					return nil
				end
				mesh = part
			end
		end
	end
	if not mesh or mesh.MeshId == "" then
		return nil
	end
	-- Uniform importer scale may differ. Reject a different asset or a sideways export before touching the hub.
	local raw = mesh.MeshSize
	if raw.Z <= 0 or math.abs(raw.X / raw.Z - surface.size.X / surface.size.Z) > 0.012
		or math.abs(raw.Y / raw.Z - surface.size.Y / surface.size.Z) > 0.0015 then
		return nil
	end
	return mesh
end

local obsoletePaving: { [string]: { string } } = {
	-- Keep _Baked_Hub_PlotBridge* templates used by BridgeBuilder. Only the old rectangular hub paths go away.
	HubCobblePaths = { "^Hub_GateSpoke_%d+$", "^Hub_PilgrimsWay$", "^Hub_SpurPath$", "^Hub_OverlookTerraceTop$", "^Hub_PlazaApronDeck$" },
	GardenPaths = { "^GardenPath$", "^GardenPathKerb$" },
	RingPromenade = { "^RingDeck_%d+$", "^RingKerb$", "^RingBollard$", "^RingBollardCap$" },
	PilgrimsWay = { "^Boulevard$", "^BoulevardKerb_", "^CrimsonRunner$", "^RunnerGoldEdge_", "^RunnerSlateTrim_", "^RunnerMedallion$" },
	RunesmithApproach = { "^ForgeWay_Deck$", "^ForgeWay_Kerb$", "^ForgePathRune$" },
	RaidApproach = { "^RiftWay_Deck$", "^RiftWay_Kerb$", "^RiftPathRune$" },
	MoonbridgeGarden = { "^MoonbridgeWalk_Deck$", "^MoonbridgeWalk_Kerb$" },
	LeaderboardPavilion = { "^LeaderboardSpoke_Deck$", "^LeaderboardSpoke_Kerb$" },
	Gazebo = { "^PavilionSpoke_Deck$", "^PavilionSpoke_Kerb$" },
	GateLandings = { "^Apron$" },
}

local function clearFormerPaving(commons: Instance)
	for group, patterns in obsoletePaving do
		local container = commons:FindFirstChild(group)
		if not container then
			continue
		end
		for _, part in container:GetDescendants() do
			if part:IsA("BasePart") then
				for _, pattern in patterns do
					if part.Name:match(pattern) then
						part:Destroy()
						break
					end
				end
			end
		end
	end
end

-- A surveyed model is located by an actual mesh point, since imported models can have different pivots.
local function applyFixtures(commons: Instance, origin: Vector3)
	for path, rules in fixtures do
		local group: Instance? = commons
		for _, component in path:split(".") do
			group = group and group:FindFirstChild(component)
		end
		if not group then
			continue
		end
		for _, target in group:GetChildren() do
			if not (target:IsA("BasePart") or target:IsA("Model")) or target:GetAttribute("MoonbridgeGardenMoved") then
				continue
			end
			for _, rule in (rules :: any) do
				local kind, name, x, z, dx, dz = table.unpack(rule)
				local match = false
				if kind == "prefix" then
					match = target:IsA("BasePart") and target.Name:sub(1, #name) == name
				elseif kind == "namedModel" then
					match = target:IsA("Model") and target.Name == name
				else
					local marker: Instance? = nil
					if kind == "model" and target:IsA("Model") then
						marker = target:FindFirstChild(name, true)
					elseif kind == "part" and target.Name == name then
						marker = target
					end
					if marker and marker:IsA("BasePart") then
						local pos = marker.Position - origin
						match = math.abs(pos.X - x) < 0.1 and math.abs(pos.Z - z) < 0.1
					end
				end
				if match then
					if dx then
						target:PivotTo(target:GetPivot() + Vector3.new(dx, 0, dz))
						target:SetAttribute("MoonbridgeGardenMoved", true)
					else
						target:Destroy()
					end
					break
				end
			end
		end
	end
end

local function positionLamps(commons: Instance, origin: Vector3)
	for _, site in lamps do
		local model = commons:FindFirstChild(site.name, true)
		local foot = origin + Vector3.new(site.x, site.y, site.z)
		local direction = Vector3.new(site.dx, 0, site.dz)
		if not model then
			local host = if site.name:match("^GothicLantern_Path_") then commons:FindFirstChild("Garden") else nil
			model = LanternSpawner.Spawn(host or commons, CFrame.lookAt(foot, foot + direction), site.name)
		end
		if not (model and model:IsA("Model")) then
			continue
		end
		local base = model:FindFirstChild("Lantern_StoneBase", true)
		local glass = model:FindFirstChild("Lantern_Glass", true) or model:FindFirstChild("Lantern_Cage", true)
		if not (base and base:IsA("BasePart") and glass and glass:IsA("BasePart")) then
			continue
		end
		local beam = glass.Position - base.Position
		local deltaYaw = math.atan2(beam.Z * direction.X - beam.X * direction.Z, beam:Dot(direction))
		local basis, size = base.CFrame, base.Size
		local halfHeight = (math.abs(basis.RightVector.Y) * size.X + math.abs(basis.UpVector.Y) * size.Y
			+ math.abs(basis.LookVector.Y) * size.Z) * 0.5
		local center = foot + Vector3.yAxis * halfHeight
		if (center - base.Position).Magnitude > 0.003 or math.abs(deltaYaw) > 0.001 then
			model:PivotTo(CFrame.new(center) * CFrame.Angles(0, deltaYaw, 0) * (model:GetPivot() - base.Position))
		end
	end
end

function MoonbridgeGardens.Apply(commons: Instance): boolean
	if not HubLayout.IsCircular then
		return false
	end
	local current = commons:FindFirstChild(NAME)
	local template = importedPath()
	if not template then
		return false
	end
	local fresh = not (current and current:IsA("MeshPart") and current.MeshId == template.MeshId)
	local origin = HubLayout.HubCentre
	if fresh then
		local new = template:Clone()
		new.Name = NAME
		new.Size = surface.size
		-- Same Blender axis mapping as CompassCourtPaths. MeshPart local zero is its bounds center.
		new.CFrame = CFrame.new(origin + surface.center) * CFrame.Angles(0, math.pi, 0)
		new.PivotOffset = new.CFrame:ToObjectSpace(CFrame.new(origin))
		new.Anchored = true
		new.CanCollide = false
		new.CanQuery = false
		new.CanTouch = false
		new.CastShadow = false
		new.Massless = true
		new.Color = Color3.new(1, 1, 1)
		new.Parent = commons
		if current then
			current:Destroy()
		end
	end
	local firstInstall = commons:GetAttribute("MoonbridgeGardensInstalled") ~= true
	if fresh or firstInstall then
		clearFormerPaving(commons)
		applyFixtures(commons, origin)
	end
	positionLamps(commons, origin)
	commons:SetAttribute("MoonbridgeGardensInstalled", true)
	return fresh or firstInstall
end

return MoonbridgeGardens

