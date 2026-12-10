--!strict
-- Imported shell and display stonework. Roll state, attachments, prompts and emitters
-- belong to the forge and are retained when its art is mounted.
local ServerStorage = game:GetService("ServerStorage")

local Smithy = {}
Smithy.TemplateName = "CrownfireSmithy"
Smithy.SlotOffsets = {
	Vector3.new(-0.5, 0, 6.6), Vector3.new(7.25, 0, 6.6), Vector3.new(15, 0, 6.6),
	Vector3.new(-0.5, 0, -3.4), Vector3.new(7.25, 0, -3.4), Vector3.new(15, 0, -3.4),
}

function Smithy.GetTemplate(): Model?
	local template = ServerStorage:FindFirstChild(Smithy.TemplateName)
	return if template and template:IsA("Model") then template else nil
end

local function calibratedCopy(template: Model, target: CFrame, scale: number): (Model, { [string]: MeshPart })
	local art = template:Clone()
	local meshes: { [string]: MeshPart } = {}
	for _, child in art:GetDescendants() do
		if child:IsA("MeshPart") then
			assert(child.Name:match("^Crown_") and not meshes[child.Name], "Unexpected forge mesh: " .. child.Name)
			meshes[child.Name] = child
		end
	end
	for _, name in { "Crown_Origin", "Crown_Right", "Crown_Front", "Crown_HearthStone", "Crown_Terrace", "Crown_Anvil" } do
		assert(meshes[name], "Missing forge mesh: " .. name)
	end
	for i = 1, #Smithy.SlotOffsets do
		assert(meshes["Crown_Pedestal_" .. i] and meshes["Crown_Rune_" .. i], "Incomplete forge display " .. i)
	end

	-- Three centered landmarks survive Studio's unit and axis conversions, as well as a moved import.
	local origin, right, front = meshes.Crown_Origin, meshes.Crown_Right, meshes.Crown_Front
	local x = right.Position - origin.Position
	local z = front.Position - origin.Position
	assert(x.Magnitude > 0.001 and math.abs(z.Magnitude / x.Magnitude - 1) < 0.01
		and math.abs(x.Unit:Dot(z.Unit)) < 0.01, "Invalid forge calibration markers")
	art:ScaleTo(art:GetScale() * scale * 10 / x.Magnitude)
	local source = CFrame.fromMatrix(origin.Position, x.Unit, z.Unit:Cross(x.Unit).Unit)
	art:PivotTo(target * source:ToObjectSpace(art:GetPivot()))
	return art, meshes
end

local V = Vector3.new
-- Broad solids only. The anvil's collision stays inside its existing clickable box.
local COLLIDERS = {
	{ "Terrace", V(0, 0.265, 0), V(38, 0.53, 28) },
	{ "Hearth", V(-10.5, 5.3, -9.35), V(11.6, 9.54, 8) },
	{ "Anvil", V(-11.5, 2.48, 5.2), V(3.25, 3.9, 2.7) },
	{ "Workbench", V(11.25, 1.765, -10.6), V(6.6, 2.47, 2.6) },
	{ "Rack", V(3.7, 2.465, -11.4), V(5.8, 3.87, 1.35) },
	{ "Barrel", V(16.6, 1.855, -10.4), V(2.3, 2.65, 2.3) },
}
local function addColliders(container: Folder, cf: CFrame, scale: number)
	for _, box in COLLIDERS do
		local collider = Instance.new("Part")
		collider.Name = "Collision" .. (box[1] :: string)
		collider.Size = (box[3] :: Vector3) * scale
		collider.CFrame = cf * CFrame.new((box[2] :: Vector3) * scale)
		collider.Anchored = true
		collider.Transparency = 1
		collider.CanTouch = false
		collider.CastShadow = false
		collider.Parent = container
	end
end

-- These names belong to static art from the procedural and legacy FBX builders.
local OLD_PREFIXES = { "Terrace", "Canopy", "Smelter", "Rack", "Quench", "Col_", "OpenForge" }
local OLD_NAMES = {
	ForgeToolBench = true, BenchLeg = true, WoodenBarrel = true, BarrelHoop = true,
	BrazierPlinth = true, BrazierBowl = true, AnvilStonePlinth = true, AnvilOakBlock = true,
	AnvilIronHoopTop = true, AnvilIronHoopLow = true, AnvilBase = true, AnvilWaist = true,
	AnvilWorkingBody = true, AnvilSteelFace = true, AnvilGoldFiligree = true,
	AnvilHorn = true, AnvilHammerShaft = true, AnvilHammerHead = true,
}
local OLD_DISPLAY = { "PedestalBase", "PedestalColumn", "PedestalBronzeCollar", "PedestalCap", "PedestalPad", "RuneRing" }
local MARKERS = { Crown_Origin = true, Crown_Front = true, Crown_Right = true }

function Smithy.Mount(forge: Model, template: Model)
	if forge:FindFirstChild("CrownfireArt") then return end
	local root = forge.PrimaryPart
	local displays = forge:FindFirstChild("Pedestals")
	assert(root and displays, "Expected an open forge with its pedestal gallery")
	local scale = forge:GetScale()
	local center = root.CFrame * CFrame.new(0, -root.Size.Y / 2, 0)
	local art, meshes = calibratedCopy(template, center, scale)
	local slots: { Model } = {}
	for i = 1, #Smithy.SlotOffsets do
		local slot = displays:FindFirstChild("Pedestal_" .. i)
		assert(slot and slot:IsA("Model") and slot.PrimaryPart and slot.PrimaryPart.Name == "PedestalRoot",
			"Missing live forge display " .. i)
		slots[i] = slot
	end
	local shell = Instance.new("Folder")
	shell.Name = "CrownfireArt"
	addColliders(shell, center, scale)

	for _, child in forge:GetChildren() do
		if child:IsA("BasePart") or child:IsA("Model") then
			local obsolete = OLD_NAMES[child.Name] == true
			for _, prefix in OLD_PREFIXES do
				if string.sub(child.Name, 1, #prefix) == prefix then obsolete = true; break end
			end
			if obsolete then child:Destroy() end
		end
	end
	for _, name in { "BrazierFireLeft", "BrazierFireRight", "ChimneySmokeAnchor", "GlowingEmbers" } do
		local emitterHost = forge:FindFirstChild(name)
		if emitterHost and emitterHost:IsA("BasePart") then emitterHost.Transparency = 1 end
	end
	for i, slot in slots do
		local oldRune = slot:FindFirstChild("RuneRing")
		local runeColor = if oldRune and oldRune:IsA("BasePart") then oldRune.Color else Color3.fromRGB(186, 138, 68)
		for _, name in OLD_DISPLAY do
			local old = slot:FindFirstChild(name)
			if old then old:Destroy() end
		end
		local stone, rune = meshes["Crown_Pedestal_" .. i], meshes["Crown_Rune_" .. i]
		rune.Name = "RuneRing"
		rune.TextureID = ""
		local coating = rune:FindFirstChildOfClass("SurfaceAppearance")
		if coating then coating:Destroy() end
		rune.Color, rune.Material = runeColor, Enum.Material.Neon
		local sourceRoot = center * CFrame.new((Smithy.SlotOffsets[i] + V(0, 2.08, 0)) * scale)
		local targetRoot = (slot.PrimaryPart :: BasePart).CFrame
		for _, mesh in { stone, rune } do
			mesh.CFrame = targetRoot * sourceRoot:ToObjectSpace(mesh.CFrame)
			mesh.Transparency = if slot:GetAttribute("Unlocked") == true then 0 else 1
			mesh.Parent = slot
		end
	end
	for name, mesh in meshes do
		mesh.Anchored = true
		mesh.CanCollide, mesh.CanTouch, mesh.CanQuery = false, false, false
		if not MARKERS[name] and not name:match("^Crown_Pedestal_%d+$") and not name:match("^Crown_Rune_%d+$") then
			mesh.Parent = shell
		end
	end
	for name in MARKERS do meshes[name]:Destroy() end
	art:Destroy()
	shell.Parent = forge
end

-- Upgrade cached plot buildings and the reusable server prefab without rebuilding their controllers.
function Smithy.Refresh(forge: Instance?)
	if forge and forge:IsA("Model") and not forge:FindFirstChild("CrownfireArt") then
		local template = Smithy.GetTemplate()
		if template then Smithy.Mount(forge, template) end
	end
end

return Smithy
