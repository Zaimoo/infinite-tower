--!strict
-- Only the visible training geometry is exchanged. The facility and its gameplay objects keep their identity.
local ServerStorage = game:GetService("ServerStorage")
local shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Rules = require(shared:WaitForChild("Util"):WaitForChild("FacilityWorkerRules"))
local drill = Rules.Facilities.TrainingGrounds
local facilityInPlot = CFrame.new(drill.Center) * CFrame.Angles(0, drill.RotationY, 0)

local Court = {}
Court.TemplateName = "StarwatchDrillCourt"
Court.ArtName = "StarwatchArt"

local markers = { Fit_Origin = true, Fit_Right = true, Fit_Front = true }
local legacyMeshes = { Arena_Floor = true, Entrance_Archway = true, Perimeter_Fence = true, Training_Props = true }
local required = {
	"Fit_Origin", "Fit_Right", "Fit_Front", "Arena_Floor", "Target_Left", "Target_Right", "Practice_Sword_Rack", "Kata_Inspection_Rack",
	"Starwatch_SlateFlags", "Starwatch_BrassInlay", "Starwatch_LimestoneStations", "Starwatch_PerimeterRails",
	"Starwatch_FencePiers", "Starwatch_GatePiers", "Starwatch_BronzeWings", "Starwatch_GateJewels", "Starwatch_StarPennants",
	"Indigo_Rolled_Mats", "Left_Gear_Crate", "Right_Gear_Crate", "Training_Rope_Coil",
}
for i = 1, Rules.DummyCount do
	for _, suffix in { "_Base", "_Body" } do
		local name = "Dummy_" .. i .. suffix
		table.insert(required, name)
		legacyMeshes[name] = true
	end
end

function Court.GetTemplate(): Model?
	local imported = ServerStorage:FindFirstChild(Court.TemplateName)
	if imported and imported:IsA("Model") then return imported end
	local models = ServerStorage:FindFirstChild("FacilityModels")
	local packaged = models and models:FindFirstChild(Court.TemplateName)
	return if packaged and packaged:IsA("Model") then packaged else nil
end

function Court.IsMounted(training: Instance): boolean
	local art = training:FindFirstChild(Court.ArtName)
	if not art then return false end
	for _, name in required do
		if not markers[name] and not art:FindFirstChild(name) then return false end
	end
	return true
end

local function meshIndex(template: Model): { [string]: MeshPart }
	local meshes: { [string]: MeshPart } = {}
	for _, obj in template:GetDescendants() do
		if obj:IsA("MeshPart") then
			assert(not meshes[obj.Name], "Duplicate training mesh " .. obj.Name)
			assert(obj.MeshId ~= "", "Unuploaded training mesh " .. obj.Name)
			meshes[obj.Name] = obj
		else
			assert(obj:IsA("Model") or obj:IsA("Folder") or obj:IsA("SurfaceAppearance") or obj:IsA("PackageLink"),
				"Unexpected object in training FBX: " .. obj:GetFullName())
		end
	end
	for _, name in required do
		assert(meshes[name], "Missing training mesh " .. name)
	end
	return meshes
end

local function markerFrame(meshes: { [string]: MeshPart }): (CFrame, number)
	local origin = meshes.Fit_Origin.Position
	local right, front = meshes.Fit_Right.Position - origin, meshes.Fit_Front.Position - origin
	assert(right.Magnitude > 0.001 and math.abs(front.Magnitude / right.Magnitude - 1) < 0.01
		and math.abs(right.Unit:Dot(front.Unit)) < 0.01, "Invalid training calibration markers")
	return CFrame.fromMatrix(origin, right.Unit, front.Unit:Cross(right.Unit).Unit), right.Magnitude
end

function Court.ValidateTemplate(template: Model): (boolean, string)
	local ok, message = pcall(function() markerFrame(meshIndex(template)) end)
	return ok, if ok then "Valid Starwatch FBX" else tostring(message)
end

-- Prepare the entire replacement off-tree. MeshPart geometry centers survive all FBX pivot and unit conversions.
function Court.Prepare(training: Model, template: Model): Model
	local root = training.PrimaryPart
	assert(root and root.Name == "PrimaryRoot", "Expected the training facility's PrimaryRoot")
	local center = root.CFrame * CFrame.new(0, -root.Size.Y / 2, 0)
	local targetScale = training:GetScale()
	local meshes = meshIndex(template)
	local source, span = markerFrame(meshes)
	local ratio = 10 * targetScale / span
	local art = Instance.new("Model")
	art.Name = Court.ArtName
	art.WorldPivot = center
	for name, mesh in meshes do
		if not markers[name] then
			local copy = mesh:Clone()
			local offset = source:ToObjectSpace(mesh.CFrame)
			copy.Size = mesh.Size * ratio
			copy.CFrame = center * CFrame.new(offset.Position * ratio) * offset.Rotation
			copy.PivotOffset = CFrame.new(mesh.PivotOffset.Position * ratio) * mesh.PivotOffset.Rotation
			copy.Anchored = true
			copy.CanCollide, copy.CanTouch, copy.CanQuery = false, false, false
			if name == "Arena_Floor" then copy.CastShadow = false end
			copy.Parent = art
		end
	end
	for i = 1, Rules.DummyCount do
		local bodyName = "Dummy_" .. i .. "_Body"
		local body = art:FindFirstChild(bodyName) :: MeshPart
		local existing = training:FindFirstChild(bodyName, true)
		local p = facilityInPlot:PointToObjectSpace(Rules.GetDummyPlotPosition(i))
		local bodyCenter = center:PointToObjectSpace(body.Position) / targetScale
		assert(Vector2.new(p.X - bodyCenter.X, p.Z - bodyCenter.Z).Magnitude < 0.4, "Misaligned training dummy " .. i)
		local pivot = if existing and existing:IsA("BasePart") then existing:GetPivot()
			else center * CFrame.new(Vector3.new(p.X, 1.23, p.Z) * targetScale) * CFrame.Angles(0, math.pi, 0)
		body.PivotOffset = body.CFrame:ToObjectSpace(pivot)
	end
	for i, name in { "Target_Left", "Target_Right" } do
		local board = art:FindFirstChild(name) :: MeshPart
		local p = facilityInPlot:PointToObjectSpace(Rules.BullseyeTargetsPlot[i])
		local aim = center:PointToWorldSpace(p * targetScale)
		assert((board.Position - aim).Magnitude < 1.2 * targetScale, "Misaligned bullseye " .. name)
		board.PivotOffset = board.CFrame:ToObjectSpace(CFrame.new(aim) * board:GetPivot().Rotation)
	end
	return art
end

-- Return the previous geometry with its original parents for Studio undo or a failed multi-plot transaction.
function Court.Exchange(training: Model, art: Model): { { Part: Instance, Home: Instance } }
	local removed: { { Part: Instance, Home: Instance } } = {}
	local previous = training:FindFirstChild(Court.ArtName)
	for _, child in training:GetDescendants() do
		if child == previous or (child:IsA("MeshPart") and legacyMeshes[child.Name]
			and (not previous or not child:IsDescendantOf(previous))) then
			table.insert(removed, { Part = child, Home = child.Parent :: Instance })
		end
	end
	-- The former timber roof blocked jumping over the entrance. Starwatch has an open gateway.
	local header = training:FindFirstChild("ArchHeaderCollider")
	local blocker = if header and header:IsA("BasePart") then header else nil
	local flags = if blocker then { blocker.CanCollide, blocker.CanTouch, blocker.CanQuery } else {}
	local ok, err = pcall(function()
		for _, item in removed do item.Part.Parent = nil end
		art.Parent = training
		if blocker then blocker.CanCollide, blocker.CanTouch, blocker.CanQuery = false, false, false end
	end)
	if not ok then
		art.Parent = nil
		for _, item in removed do item.Part.Parent = item.Home end
		if blocker then blocker.CanCollide, blocker.CanTouch, blocker.CanQuery = flags[1], flags[2], flags[3] end
		error(err)
	end
	return removed
end

function Court.Mount(training: Model, template: Model): (boolean, string)
	if Court.IsMounted(training) then return true, "Already mounted" end
	local ok, art = pcall(Court.Prepare, training, template)
	if not ok then return false, tostring(art) end
	for _, item in Court.Exchange(training, art) do item.Part:Destroy() end
	return true, "Mounted Starwatch"
end

function Court.Refresh(training: Instance?)
	if training and training:IsA("Model") and not Court.IsMounted(training) then
		local template = Court.GetTemplate()
		if template then
			local ok, reason = Court.Mount(training, template)
			if not ok then warn("[StarwatchDrillCourt]", reason) end
		end
	end
end

return Court
