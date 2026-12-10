--!strict
-- The FBX includes point markers at the sculpted openings, pool surfaces, and blessing ornaments.
-- Measure them after import so changes to the importer's units or axes also transform the water.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WardensSpring = {}
WardensSpring.Name = "WardensSpring"
WardensSpring.CompassRevision = 3
-- First-edition FBXs predate the ground and front-rim markers.
local FIRST_SPILLWAY_SPACING = 14.24
local FIRST_SPILLWAY_HEIGHT = 6.46
WardensSpring.RimApothem = 12.57
WardensSpring.RimHeight = 2.30
export type ColliderSpec = {
	Name: string, Kind: "Cylinder" | "Box", RootPart: boolean?, Position: Vector3,
	Diameter: number?, Height: number?, Size: Vector3?, YawDeg: number?,
}
local REQUIRED = { "Warden_BasinStone", "Warden_UpperWater", "Warden_LowerWater",
	"Warden_BlessingChest", "Warden_BlessingHand", "Warden_BlessingHalo" }
for i = 1, 5 do
	table.insert(REQUIRED, "Warden_Spout_" .. i)
	table.insert(REQUIRED, "Warden_Impact_" .. i)
end

function WardensSpring.GetColliderSpecs(compass: boolean?): { ColliderSpec }
	if compass then
		-- The four flumes and the pedestal sit inside one walkable circular basin.
		local specs: { ColliderSpec } = {
			{ Name = "PlazaBase", Kind = "Cylinder", Position = Vector3.new(0, 0.6, 0), Diameter = 24.7, Height = 1.2 },
			{ Name = "Pedestal", Kind = "Cylinder", Position = Vector3.new(0, 4.95, 0), Diameter = 6.3, Height = 8.9 },
			{ Name = "Goddess", Kind = "Cylinder", Position = Vector3.new(-0.30, 14.6, 0), Diameter = 2.25, Height = 10.4 },
		}
		local rimRadius = 12.02
		for i = 0, 23 do
			local angle = i * math.pi / 12
			table.insert(specs, {
				Name = "BasinWall_" .. i, Kind = "Box", YawDeg = i * 15,
				Position = Vector3.new(math.sin(angle) * rimRadius, 1.25, math.cos(angle) * rimRadius),
				Size = Vector3.new(2 * rimRadius * math.tan(math.pi / 24), 2.5, 1.1),
			})
		end
		for i = 0, 3 do
			local angle = math.rad(45 + i * 90)
			table.insert(specs, {
				Name = "Flume_" .. i, Kind = "Box", YawDeg = 45 + i * 90,
				Position = Vector3.new(math.sin(angle) * 5.25, 4.8, math.cos(angle) * 5.25),
				Size = Vector3.new(1.9, 1.5, 4.8),
			})
		end
		return specs
	end

	local specs: { ColliderSpec } = {
		{ Name = "PlazaBase", Kind = "Cylinder", Position = Vector3.new(0, 0.68, 0), Diameter = 25.1, Height = 1.36 },
		{ Name = "CatchBowl", Kind = "Cylinder", Position = Vector3.new(0, 5.72, 0), Diameter = 13.0, Height = 1.45 },
		{ Name = "StatuePlinth", Kind = "Cylinder", Position = Vector3.new(0, 6.79, 0), Diameter = 4.64, Height = 0.82 },
		{ Name = "StatueSkirt", Kind = "Cylinder", Position = Vector3.new(0, 10.7, 0), Diameter = 3.5, Height = 7.0 },
		{ Name = "StatueBody", Kind = "Cylinder", Position = Vector3.new(0, 17.3, 0), Diameter = 2.35, Height = 6.2 },
		{ Name = "StatueHead", Kind = "Cylinder", Position = Vector3.new(0, 21.9, 0), Diameter = 1.6, Height = 3.0 },
	}
	local midRadius = (WardensSpring.RimApothem + 11.33) / 2
	for i = 0, 3 do
		local angle = math.rad(45 + i * 90)
		table.insert(specs, {
			Name = "BowlPier_" .. i, Kind = "Box",
			Position = Vector3.new(math.sin(angle) * 3.87, 2.97, math.cos(angle) * 3.87),
			Size = Vector3.new(1.51, 3.38, 1.51),
		})
	end
	for i = 0, 7 do
		local angle = math.rad(i * 45)
		table.insert(specs, {
			Name = "BasinWall_" .. i, Kind = "Box", YawDeg = i * 45,
			Position = Vector3.new(math.sin(angle) * midRadius, WardensSpring.RimHeight / 2, math.cos(angle) * midRadius),
			Size = Vector3.new(2 * midRadius * math.tan(math.pi / 8), WardensSpring.RimHeight, 1.24),
		})
	end
	return specs
end

function WardensSpring.GetTemplate(): Model?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local custom = assets and assets:FindFirstChild("CustomFacilityMeshes")
	local template = custom and custom:FindFirstChild(WardensSpring.Name)
	return if template and template:IsA("Model") then template else nil
end

local function indexMeshes(template: Model): { [string]: MeshPart }
	local meshes: { [string]: MeshPart } = {}
	for _, item in template:GetDescendants() do
		if item:IsA("MeshPart") then
			assert(not meshes[item.Name], "Duplicate fountain mesh: " .. item.Name)
			meshes[item.Name] = item
		end
	end
	for _, name in REQUIRED do
		assert(meshes[name], "Missing Warden's Spring mesh: " .. name)
	end
	return meshes
end

function WardensSpring.AddArt(fountain: Model, template: Model, holder: BasePart): ({ [string]: Vector3 }, MeshPart, MeshPart)
	local art = template:Clone()
	local meshes = indexMeshes(art)
	local front, back = meshes.Warden_Spout_2, meshes.Warden_Spout_4
	local lipCenter = (front.Position + back.Position) / 2
	local landingCenter = (meshes.Warden_Impact_2.Position + meshes.Warden_Impact_4.Position) / 2
	local up = (lipCenter - landingCenter).Unit
	local forward = front.Position - back.Position
	local distance = forward.Magnitude
	assert(distance > 0.001, "The front and back spillway markers overlap")
	local origin, rim, compass = meshes.Warden_GroundOrigin, meshes.Warden_FrontRim, meshes.Warden_DesignCompass
	local scale = FIRST_SPILLWAY_SPACING / distance
	if compass then
		assert(origin and rim, "The compass fountain requires its ground and front-rim markers")
		up = (compass.Position - origin.Position).Unit
		local toRim = rim.Position - origin.Position
		forward = toRim - up * toRim:Dot(up)
		local radius = forward.Magnitude
		assert(radius > 0.001, "Front rim must extend forward of the fountain origin")
		scale = WardensSpring.RimApothem / radius
		fountain:SetAttribute("WardensSpringRevision", WardensSpring.CompassRevision)
	end
	art:ScaleTo(art:GetScale() * scale)

	local ground = if compass then origin.Position else (front.Position + back.Position) / 2 - up * FIRST_SPILLWAY_HEIGHT
	local facing = CFrame.lookAt(ground, ground + forward.Unit, up)
	art:PivotTo(facing:ToObjectSpace(art:GetPivot()))
	local points: { [string]: Vector3 } = {}
	for name, mesh in meshes do
		-- Flatten FBX importer wrappers, including any mesh-to-mesh hierarchy, before stripping markers.
		mesh.Parent = fountain
		mesh.Anchored = true
		mesh.CanCollide = false
		mesh.CanTouch = false
		mesh.CanQuery = false
		if name:match("^Warden_Spout_") or name:match("^Warden_Impact_") or name:match("^Warden_Blessing")
			or mesh == origin or mesh == rim or mesh == compass then
			points[name] = mesh.Position
		end
	end
	for name, position in points do
		if name:match("^Warden_Blessing") then
			local anchor = Instance.new("Attachment")
			anchor.Name = name
			anchor.Position = position
			anchor.Parent = holder
		end
		meshes[name]:Destroy()
	end
	art:Destroy()
	local lower, upper = meshes.Warden_LowerWater, meshes.Warden_UpperWater
	lower.Name, upper.Name = "Tier1_WaterPool", "Tier2_WaterPool"
	return points, lower, upper
end

return WardensSpring
