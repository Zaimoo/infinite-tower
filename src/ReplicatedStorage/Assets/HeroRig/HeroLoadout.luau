--!strict
-- ReplicatedStorage/Assets/HeroRig/HeroLoadout.luau
-- Equips an artifact onto a rendered hero (hero-rig-rebuild-plan.md, Phase 5): resolves the
-- weapon prefab, clones and styles it, and sockets it with HeroSockets.
--
-- `entity` is the renderer's model that carries the EquippedArtifactId/Type attributes;
-- `rig` is the hero rig inside it (ArtPackVisual).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HeroSockets = require(script.Parent:WaitForChild("HeroSockets"))

local Assets = ReplicatedStorage:WaitForChild("Assets")
local WeaponModelBuilder = require(Assets:WaitForChild("WeaponModelBuilder")) :: any
local ArtifactCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("ArtifactCatalog")) :: any

local HeroLoadout = {}

type PendingEquip = {
	ChildConn: RBXScriptConnection,
	DestroyConn: RBXScriptConnection,
}

local pendingByRig: { [Model]: PendingEquip } = {}

local function cancelPending(rig: Model)
	local pending = pendingByRig[rig]
	if pending then
		pendingByRig[rig] = nil
		pending.ChildConn:Disconnect()
		pending.DestroyConn:Disconnect()
	end
end

local function weaponsFolder(): Instance?
	local folder = Assets:FindFirstChild("Weapons")
	if folder then
		return folder
	end
	-- Normally built by the server on start; build locally if it has not replicated.
	local ok, built = pcall(WeaponModelBuilder.EnsureWeapons)
	return if ok then built else nil
end

function HeroLoadout.Unequip(entity: Model, rig: Model)
	cancelPending(rig)
	HeroSockets.Unequip(rig)
	entity:SetAttribute("EquippedArtifactId", nil)
	entity:SetAttribute("EquippedArtifactStar", nil)
	entity:SetAttribute("EquippedArtifactType", nil)
end

-- Returns the equipped weapon type, or nil when nothing could be equipped.
-- When the server is still populating ReplicatedStorage.Assets.Weapons during startup, a missing
-- prefab is automatically equipped as soon as it replicates into Assets.Weapons.
function HeroLoadout.Equip(
	entity: Model,
	rig: Model,
	artifactId: string?,
	weaponType: string?,
	rarityIndex: number?,
	stars: number?,
	onDeferredEquip: ((resolvedType: string) -> ())?
): string?
	cancelPending(rig)
	local prefabName, resolvedType = HeroSockets.ResolvePrefab(artifactId, weaponType, ArtifactCatalog.Seeds)
	if not prefabName or not resolvedType then
		HeroLoadout.Unequip(entity, rig)
		return nil
	end
	local weapon: Model? = nil
	local folder: Instance? = nil
	if WeaponModelBuilder.IsGildedTemplate and WeaponModelBuilder.IsGildedTemplate(prefabName) then
		weapon = WeaponModelBuilder.CloneOrBuildPrefab(prefabName)
	else
		folder = weaponsFolder()
		local template = folder and folder:FindFirstChild(prefabName)
		if template and template:IsA("Model") then
			weapon = template:Clone()
		end
	end
	if not weapon then
		HeroLoadout.Unequip(entity, rig)
		-- Wait for the server's HeroAssetSetup to replicate this weapon prefab, then equip it.
		if folder then
			local childConn: RBXScriptConnection
			local destroyConn: RBXScriptConnection
			childConn = folder.ChildAdded:Connect(function(child)
				if child.Name == prefabName and child:IsA("Model") then
					cancelPending(rig)
					if rig.Parent ~= nil then
						local equipped = HeroLoadout.Equip(entity, rig, artifactId, weaponType, rarityIndex, stars)
						if equipped and onDeferredEquip then
							onDeferredEquip(equipped)
						end
					end
				end
			end)
			destroyConn = rig.Destroying:Connect(function()
				cancelPending(rig)
			end)
			pendingByRig[rig] = { ChildConn = childConn, DestroyConn = destroyConn }
		end
		return nil
	end

	-- Cosmetic styling/VFX must never prevent the weapon model itself from being socketed onto the hero.
	local okStyle, styleErr = pcall(WeaponModelBuilder.Style, weapon, artifactId, rarityIndex, stars)
	if not okStyle then
		warn(`[HeroLoadout] WeaponModelBuilder.Style failed for {prefabName}: {styleErr}`)
	end
	HeroSockets.Equip(rig, weapon, resolvedType)
	entity:SetAttribute("EquippedArtifactId", if artifactId and artifactId ~= "" then artifactId else prefabName)
	entity:SetAttribute("EquippedArtifactStar", stars or 1)
	entity:SetAttribute("EquippedArtifactType", resolvedType)
	return resolvedType
end

return table.freeze(HeroLoadout)
