--!strict
-- ReplicatedStorage/Assets/RunesmithMeshHydrator.luau
-- Shared loader/hydrator for the Blender-authored Runesmith's Anvil Sanctuary.
-- Resolves Studio-imported MeshParts under ReplicatedStorage.Assets.CustomFacilityMeshes.RunesmithSanctuary first,
-- then uploaded MeshIds in RunesmithMeshData (loaded in parallel), and in Studio edit mode falls back to building
-- the exact Blender BMesh geometry via AssetService:CreateEditableMesh() from the ServerStorage.MeshBake shard.

local AssetService = game:GetService("AssetService")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local RunesmithMeshData = require(script.Parent:WaitForChild("RunesmithMeshData"))

local RunesmithMeshHydrator = {}

local uploadedMeshCache: { [string]: MeshPart } = {}
local editableMeshCache: { [string]: MeshPart } = {}
local editableMeshObjects: { [string]: EditableMesh } = {}

local uploadLoading: { [string]: boolean } = {}

-- Loads (once) the uploaded mesh `meshId` into uploadedMeshCache. Yields.
local function loadUploadedId(meshId: string): MeshPart?
	local cached = uploadedMeshCache[meshId]
	if cached then
		return cached
	end
	while uploadLoading[meshId] do
		task.wait()
	end
	if uploadedMeshCache[meshId] then
		return uploadedMeshCache[meshId]
	end
	uploadLoading[meshId] = true
	local ok, mp = pcall(function()
		return AssetService:CreateMeshPartAsync(Content.fromUri(meshId))
	end)
	if not (ok and mp and mp:IsA("MeshPart")) then
		ok, mp = pcall(function()
			return InsertService:CreateMeshPartAsync(meshId, Enum.CollisionFidelity.Default, Enum.RenderFidelity.Automatic)
		end)
	end
	uploadLoading[meshId] = nil
	if ok and mp and mp:IsA("MeshPart") then
		uploadedMeshCache[meshId] = mp
		return mp
	end
	return nil
end

local function createFromUploadedId(meshId: string): MeshPart?
	local template = loadUploadedId(meshId)
	return if template then template:Clone() else nil
end

-- CreateMeshPartAsync yields per call, so load every uploaded mesh at once (as RaidMeshCache.LoadAll does)
-- instead of one after another. Yields until all of them have answered.
local function prefetchUploaded(meshIds: { string })
	local left = 0
	for _, meshId in meshIds do
		if not uploadedMeshCache[meshId] then
			left += 1
			task.spawn(function()
				loadUploadedId(meshId)
				left -= 1
			end)
		end
	end
	while left > 0 do
		task.wait()
	end
end

local function createFromEditableMesh(cacheKey: string, spec: RunesmithMeshData.PartMeshSpec): BasePart?
	local cached = editableMeshCache[cacheKey]
	if cached then
		return cached:Clone()
	end
	-- Studio edit mode only (the rebake path): the packed geometry lives in ServerStorage.MeshBake, and an
	-- EditableMesh built on a running server would not replicate to clients anyway.
	if not (RunService:IsStudio() and not RunService:IsRunning()) then
		return nil
	end

	local ok, built = pcall(function(): MeshPart
		local verts, tris = RunesmithMeshData.GetGeometry(spec)
		local em = AssetService:CreateEditableMesh()
		local vertCount = #verts // 3
		local vPos = table.create(vertCount)
		local vIds = table.create(vertCount)
		for idx = 1, vertCount do
			local base = (idx - 1) * 3
			local pos = Vector3.new(verts[base + 1], verts[base + 2], verts[base + 3])
			vPos[idx] = pos
			vIds[idx] = em:AddVertex(pos)
		end

		local normX = table.create(vertCount, 0)
		local normY = table.create(vertCount, 0)
		local normZ = table.create(vertCount, 0)
		for i = 1, #tris, 3 do
			local i1, i2, i3 = tris[i], tris[i + 1], tris[i + 2]
			local p1, p2, p3 = vPos[i1], vPos[i2], vPos[i3]
			if p1 and p2 and p3 then
				local c = (p2 - p1):Cross(p3 - p1)
				normX[i1] += c.X; normY[i1] += c.Y; normZ[i1] += c.Z
				normX[i2] += c.X; normY[i2] += c.Y; normZ[i2] += c.Z
				normX[i3] += c.X; normY[i3] += c.Y; normZ[i3] += c.Z
			end
		end

		local nIds = table.create(vertCount)
		for idx = 1, vertCount do
			local nx, ny, nz = normX[idx], normY[idx], normZ[idx]
			local len = math.sqrt(nx * nx + ny * ny + nz * nz)
			local nVec = if len > 1e-6 then Vector3.new(nx / len, ny / len, nz / len) else Vector3.yAxis
			nIds[idx] = em:AddNormal(nVec)
		end

		for i = 1, #tris, 3 do
			local i1, i2, i3 = tris[i], tris[i + 1], tris[i + 2]
			local a, b, c = vIds[i1], vIds[i2], vIds[i3]
			if a and b and c then
				local triId = em:AddTriangle(a, b, c)
				local na, nb, nc = nIds[i1], nIds[i2], nIds[i3]
				if na and nb and nc then
					pcall(function()
						em:SetFaceNormals(triId, { na, nb, nc })
					end)
				end
			end
		end

		local mp = AssetService:CreateMeshPartAsync(Content.fromObject(em))
		-- Keep the EditableMesh alive: destroying it while referenced by Content.fromObject(em) clears the mesh visuals.
		editableMeshObjects[cacheKey] = em
		return mp
	end)

	if ok and built then
		editableMeshCache[cacheKey] = built
		return built:Clone()
	end
	return nil
end

local function configureVisualPart(part: BasePart, spec: RunesmithMeshData.PartMeshSpec, scaleFactor: number)
	part.Name = spec.Name
	part.Size = spec.Size * scaleFactor
	part.Material = spec.Material
	part.Color = spec.Color
	part.Anchored = true
	part.PivotOffset = CFrame.identity
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	-- Physics collision is handled by explicit smooth ramp/deck/rim colliders in ReforgeService.
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	part.CastShadow = spec.Material ~= Enum.Material.Neon
end

local function findStudioTemplate(): Model?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local custom = assets and assets:FindFirstChild("CustomFacilityMeshes")
	local model = custom and custom:FindFirstChild("RunesmithSanctuary")
	if model and model:IsA("Model") and model:FindFirstChildWhichIsA("MeshPart", true) then
		return model
	end
	return nil
end

local IMPORTER_FIX = CFrame.Angles(0, math.pi, 0)

-- Detects whether a Studio-imported FBX was rotated 180 deg around Y (Bridge_WalkwayDeck sits on -Z locally).
local function studioImporterRotationFix(byName: { [string]: MeshPart }): CFrame
	local bridge = byName.Bridge_WalkwayDeck
	local anvil = byName.Anvil_BasePlate or byName.Anvil_Body
	if bridge and anvil then
		if bridge.Position.Z - anvil.Position.Z > 4 or bridge:GetAttribute("ImporterFlipped") == true then
			return IMPORTER_FIX
		end
	end
	return CFrame.identity
end

function RunesmithMeshHydrator.BuildSanctuary(parent: Instance, origin: CFrame, scale: number?): { BasePart }
	local s = scale or 1
	local specs = RunesmithMeshData.Models.runesmith_sanctuary
	assert(specs, "Missing RunesmithMeshData.Models.runesmith_sanctuary")

	local created: { BasePart } = {}
	local studioTemplate = findStudioTemplate()
	local byName: { [string]: MeshPart } = {}
	if studioTemplate then
		for _, d in studioTemplate:GetDescendants() do
			if d:IsA("MeshPart") then
				local clean = string.gsub(d.Name, "%.%d+$", "")
				byName[clean] = d
			end
		end
	end
	local studioRotFix = studioImporterRotationFix(byName)

	-- Load the uploaded meshes the Studio template does not cover, all at once.
	local wantedIds: { string } = {}
	for _, spec in ipairs(specs) do
		if not byName[spec.Name] and type(spec.MeshId) == "string" and spec.MeshId ~= "" then
			table.insert(wantedIds, spec.MeshId)
		end
	end
	prefetchUploaded(wantedIds)

	for _, spec in ipairs(specs) do
		local part: BasePart? = nil
		local localRot = CFrame.identity

		local studioPart = byName[spec.Name]
		if studioPart then
			part = studioPart:Clone()
			localRot = studioRotFix
		elseif type(spec.MeshId) == "string" and spec.MeshId ~= "" then
			part = createFromUploadedId(spec.MeshId)
			if part then
				localRot = IMPORTER_FIX
			end
		end

		if not part then
			part = createFromEditableMesh("runesmith_sanctuary:" .. spec.Name, spec)
		end

		if not part then
			part = Instance.new("Part")
		end

		local p = part :: BasePart
		configureVisualPart(p, spec, s)
		p.CFrame = origin * CFrame.new(spec.Offset * s) * localRot
		p.Parent = parent
		table.insert(created, p)
	end

	return created
end

return RunesmithMeshHydrator
