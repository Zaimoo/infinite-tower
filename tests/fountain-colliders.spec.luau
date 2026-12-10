--!strict
-- tests/fountain-colliders.spec.luau
-- FountainBuilder.GetColliderSpecs: verifies full collision coverage from ground plinth through
-- Tier 3, Tier 4 crown basin, colonnade columns, outer catch basins/piers, and the Goddess Statue.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local FacilityWorkerRules = require(ReplicatedStorage.Shared.Util.FacilityWorkerRules)
local FountainBuilder = require(nodes["ServerScriptService.BaseOverhaul.FountainBuilder"])
local WardensSpring = require(nodes["ServerScriptService.BaseOverhaul.WardensSpring"])

local passed = 0
local function test(name: string, fn: () -> ())
	fn()
	passed += 1
	print("PASS " .. name)
end

local function specBoundsY(spec: any): (number, number)
	local halfH = if spec.Kind == "Cylinder" then (spec.Height or 0) * 0.5 else (spec.Size.Y * 0.5)
	return spec.Position.Y - halfH, spec.Position.Y + halfH
end

local function specOuterRadius(spec: any): number
	local radialDist = math.sqrt(spec.Position.X ^ 2 + spec.Position.Z ^ 2)
	if spec.Kind == "Cylinder" then
		return radialDist + (spec.Diameter or 0) * 0.5
	end
	local halfDiag = math.sqrt((spec.Size.X * 0.5) ^ 2 + (spec.Size.Z * 0.5) ^ 2)
	return radialDist + halfDiag
end

test("every upper fountain layer and statue segment has a solid collider spec", function()
	local specs = FountainBuilder.GetColliderSpecs()
	local byName: { [string]: any } = {}
	for _, spec in ipairs(specs) do
		assert(byName[spec.Name] == nil, "duplicate collider name: " .. spec.Name)
		byName[spec.Name] = spec
	end

	local required = {
		"PlazaBase",
		"Tier1_OuterWall",
		"Tier2_BasinBody",
		"Tier3_CorePillarCollider",
		"Tier3_TopBasin",
		"Tier4_PedestalCollider",
		"Tier4_CrownBasinCollider",
		"StatuePlinthCollider",
		"GoddessStatue_SkirtCollider",
		"GoddessStatue_TorsoCollider",
		"GoddessStatue_HeadCollider",
	}
	for _, name in ipairs(required) do
		assert(byName[name] ~= nil, "missing required collider: " .. name)
	end
	for k = 1, 4 do
		assert(byName["Tier1_CornerPierCollider_" .. k] ~= nil, "missing corner pier collider " .. k)
		assert(byName["CatchBasin_Collider_" .. k] ~= nil, "missing catch basin collider " .. k)
	end
	for k = 1, 8 do
		assert(byName["GothicColCollider_" .. k] ~= nil, "missing colonnade column collider " .. k)
	end
end)

test("central fountain axis has continuous collision with no vertical gaps from ground to statue crown", function()
	local specs = FountainBuilder.GetColliderSpecs()
	for step = 1, 234 do
		local y = step * 0.1
		local covered = false
		for _, spec in ipairs(specs) do
			if spec.Kind == "Cylinder" and math.abs(spec.Position.X) < 0.01 and math.abs(spec.Position.Z) < 0.01 then
				local minY, maxY = specBoundsY(spec)
				if y >= minY - 1e-4 and y <= maxY + 1e-4 then
					covered = true
					break
				end
			end
		end
		assert(covered, string.format("vertical collision gap at Y = %.2f", y))
	end
end)

test("all fountain colliders stay inside PlazaFountainClearRadius", function()
	local specs = FountainBuilder.GetColliderSpecs()
	local maxAllowed = FacilityWorkerRules.PlazaFountainClearRadius
	for _, spec in ipairs(specs) do
		local r = specOuterRadius(spec)
		assert(r < maxAllowed, string.format("%s extends to radius %.2f >= %.2f", spec.Name, r, maxAllowed))
	end
end)

test("Warden's Spring octagonal rim follows the new basin and leaves all walkways clear", function()
	local sides = 0
	for _, spec in WardensSpring.GetColliderSpecs() do
		local r = math.sqrt(spec.Position.X ^ 2 + spec.Position.Z ^ 2)
		if spec.Name:match("^BasinWall_") then
			sides += 1
			local size = assert(spec.Size)
			assert(math.abs(r + size.Z / 2 - WardensSpring.RimApothem) < 0.001)
			assert(math.abs(spec.Position.Y + size.Y / 2 - WardensSpring.RimHeight) < 0.001)
			assert(math.sqrt((r + size.Z / 2)^2 + (size.X / 2)^2) < FacilityWorkerRules.PlazaFountainClearRadius)
		else
			assert(r + (spec.Diameter or 0) / 2 < FacilityWorkerRules.PlazaFountainClearRadius)
		end
	end
	assert(sides == 8)
end)

test("compass fountain follows the round rim and the four radial flumes", function()
	local sides = 0
	local flumes = 0
	for _, spec in WardensSpring.GetColliderSpecs(true) do
		local index = tonumber(spec.Name:match("^BasinWall_(%d+)$"))
		if index then
			local size = assert(spec.Size)
			local radial = math.sqrt(spec.Position.X ^ 2 + spec.Position.Z ^ 2)
			local outer = radial + size.Z * 0.5
			assert(math.abs(outer - 12.57) < 0.001)
			assert(math.abs(spec.Position.Y + size.Y / 2 - 2.5) < 0.001)
			assert(math.sqrt(outer ^ 2 + (size.X / 2) ^ 2) < FacilityWorkerRules.PlazaFountainClearRadius)
			sides += 1
		elseif spec.Name:match("^Flume_") then
			assert(math.abs(spec.Position.X ^ 2 - spec.Position.Z ^ 2) < 0.001)
			flumes += 1
		end
	end
	assert(sides == 24 and flumes == 4)
end)

print(string.format("fountain-colliders.spec: %d passed", passed))
