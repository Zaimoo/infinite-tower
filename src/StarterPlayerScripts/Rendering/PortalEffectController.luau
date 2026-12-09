--!strict
-- StarterPlayerScripts/Rendering/PortalEffectController.luau
-- Client-side state machine, TweenService door hinge animator, and VFX controller
-- for the Wall-Mounted Gothic Corner Summoning Portal (`Building_Summoning` / `SummoningPortal`).
--
-- Supports both:
--   1. Instant state toggling (`SetState(portal, "Closed" | "Active", true)`)
--   2. Smooth TweenService door-opening transitions (`75°–85°` inward swing into the
--      deep Gothic archway vault) when a player approaches, interacts with `[F] Summon Heroes`,
--      or triggers a banner pull in `FacilityController.luau`.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local FacilityConfig = require(Shared:WaitForChild("Config"):WaitForChild("FacilityConfig"))
local AudioManager = require(script.Parent.Parent:WaitForChild("Audio"):WaitForChild("AudioManager"))
local HubPresence = require(script.Parent:WaitForChild("HubPresence"))

export type PortalState = "Closed" | "Active"

type DoorLeafRecord = {
	Instance: Instance,
	ClosedCF: CFrame,
	OpenCF: CFrame,
	HingeCF: CFrame?,
	RelToHinge: CFrame?,
	OpenAngleRad: number,
	AlphaValue: NumberValue,
	ActiveTween: Tween?,
}

type ManagedPortal = {
	Model: Model,
	State: PortalState,
	LeftDoor: DoorLeafRecord?,
	RightDoor: DoorLeafRecord?,
	DoorsGroup: Instance?,
	VortexGroup: Instance?,
	VortexSpinParts: { { Part: BasePart, BaseCF: CFrame, Speed: number, Axis: ("X" | "Z") } },
	LightningParts: { BasePart },
	LightningBeams: { { Beam: Beam, BaseCurve0: number, BaseCurve1: number } },
	GodRayBeams: { Beam },
	SkyBeams: { Beam },
	VolumetricShaft: BasePart?,
	PointLight: PointLight?,
	VortexEmitter: ParticleEmitter?,
	ManaSparkEmitter: ParticleEmitter?,
	SummonHoldUntil: number,
}

local PortalEffectController = {}

local ManagedPortals: { [Model]: ManagedPortal } = {}
local Started = false

local OPEN_TWEEN_INFO = TweenInfo.new(1.15, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
local CLOSE_TWEEN_INFO = TweenInfo.new(0.95, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
local LIGHT_TWEEN_INFO = TweenInfo.new(0.85, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)

local COLOR_CYAN_VORTEX = Color3.fromRGB(0, 229, 255)   -- #00E5FF Zone 4
local COLOR_RUNE_GLOW   = Color3.fromRGB(34, 211, 238)  -- #22D3EE Zone 3
local COLOR_LEGENDARY_GOLD = Color3.fromRGB(255, 215, 90)

local function setInstancePivot(inst: Instance, cf: CFrame)
	if inst:IsA("Model") then
		inst:PivotTo(cf)
	elseif inst:IsA("BasePart") then
		inst.CFrame = cf
	end
end

local function getInstancePivot(inst: Instance): CFrame
	if inst:IsA("Model") then
		return inst:GetPivot()
	elseif inst:IsA("BasePart") then
		return inst.CFrame
	end
	return CFrame.identity
end

local function setHierarchyTransparency(root: Instance?, transparency: number, skipNames: { [string]: boolean }?)
	if not root then
		return
	end
	if root:IsA("BasePart") then
		if not (skipNames and skipNames[root.Name]) then
			root.LocalTransparencyModifier = transparency
		end
	end
	for _, desc in ipairs(root:GetDescendants()) do
		if desc:IsA("BasePart") and desc.Name ~= "HingePivot" and desc.Name ~= "PrimaryRoot" then
			if not (skipNames and skipNames[desc.Name]) then
				desc.LocalTransparencyModifier = transparency
			end
		end
	end
end

local function buildDoorRecord(doorInst: Instance?, isLeft: boolean, openAngleDeg: number): DoorLeafRecord?
	if not doorInst then
		return nil
	end

	local closedCF = (doorInst:GetAttribute("ClosedCFrame") :: CFrame?) or getInstancePivot(doorInst)
	local openCF = doorInst:GetAttribute("OpenCFrame") :: CFrame?
	local hingeCF = doorInst:GetAttribute("HingeCFrame") :: CFrame?
	local openAngleRad = (doorInst:GetAttribute("OpenAngleRad") :: number?)
		or math.rad(if isLeft then -openAngleDeg else openAngleDeg)
	local relToHinge = if hingeCF then hingeCF:ToObjectSpace(closedCF) else nil

	if not openCF then
		if hingeCF and relToHinge then
			openCF = (hingeCF * CFrame.Angles(0, openAngleRad, 0)) * relToHinge
		else
			openCF = closedCF * CFrame.Angles(0, openAngleRad, 0)
		end
	end

	local alphaVal = Instance.new("NumberValue")
	alphaVal.Name = "DoorSwingAlpha"
	alphaVal.Value = 0
	alphaVal.Parent = doorInst

	local record: DoorLeafRecord = {
		Instance = doorInst,
		ClosedCF = closedCF,
		OpenCF = openCF :: CFrame,
		HingeCF = hingeCF,
		RelToHinge = relToHinge,
		OpenAngleRad = openAngleRad,
		AlphaValue = alphaVal,
		ActiveTween = nil,
	}

	alphaVal.Changed:Connect(function(alpha: number)
		if record.HingeCF and record.RelToHinge then
			setInstancePivot(
				doorInst,
				(record.HingeCF * CFrame.Angles(0, record.OpenAngleRad * alpha, 0)) * record.RelToHinge
			)
		else
			setInstancePivot(doorInst, record.ClosedCF:Lerp(record.OpenCF, alpha))
		end
	end)

	return record
end

function PortalEffectController.BindPortal(portalModel: Model): ManagedPortal?
	if ManagedPortals[portalModel] then
		return ManagedPortals[portalModel]
	end

	local summonCfg = FacilityConfig.FacilityLayout.SummoningPortal
	local openAngleDeg = (summonCfg and summonCfg.DoorOpenAngleDeg) or 80

	local doorsGroup = portalModel:FindFirstChild("Portal_Doors_ClosedMesh", true)
	local leftDoorInst = portalModel:FindFirstChild("Portal_Door_Left", true)
	local rightDoorInst = portalModel:FindFirstChild("Portal_Door_Right", true)
	local vortexGroup = portalModel:FindFirstChild("Portal_Active_VortexMesh", true)

	local spinParts: { { Part: BasePart, BaseCF: CFrame, Speed: number, Axis: ("X" | "Z") } } = {}
	local lightningParts: { BasePart } = {}
	local lightningBeams: { { Beam: Beam, BaseCurve0: number, BaseCurve1: number } } = {}

	if vortexGroup then
		for _, desc in ipairs(vortexGroup:GetDescendants()) do
			if desc:IsA("BasePart") then
				if desc.Name == "PortalVortexDisc" then
					table.insert(spinParts, { Part = desc, BaseCF = desc.CFrame, Speed = 0.85, Axis = "X" })
				elseif desc.Name == "PortalInnerCore" then
					table.insert(spinParts, { Part = desc, BaseCF = desc.CFrame, Speed = -1.45, Axis = "X" })
				elseif desc.Name == "Portal_RuneRing_Disc" then
					table.insert(spinParts, { Part = desc, BaseCF = desc.CFrame, Speed = 0.55, Axis = "Z" })
				elseif string.find(desc.Name, "LightningArc") then
					table.insert(lightningParts, desc)
				end
			end
		end
	end
	for _, desc in ipairs(portalModel:GetDescendants()) do
		if desc:IsA("BasePart") and string.find(desc.Name, "LightningArc") and not table.find(lightningParts, desc) then
			table.insert(lightningParts, desc)
		end
	end

	local godRayBeams: { Beam } = {}
	local skyBeams: { Beam } = {}
	local pointLight: PointLight? = nil
	local vortexEmitter: ParticleEmitter? = nil
	local manaSparkEmitter: ParticleEmitter? = nil

	for _, desc in ipairs(portalModel:GetDescendants()) do
		if desc:IsA("Beam") then
			if string.find(desc.Name, "GodRayBeam") then
				desc.Enabled = false
				desc:Destroy()
			elseif string.find(desc.Name, "VortexLightningBeam") then
				table.insert(lightningBeams, {
					Beam = desc,
					BaseCurve0 = desc.CurveSize0,
					BaseCurve1 = desc.CurveSize1,
				})
			elseif string.find(desc.Name, "SkyColumn") or string.find(desc.Name, "VolumetricLightColumn") then
				table.insert(skyBeams, desc)
			end
		elseif desc:IsA("Attachment") and string.find(desc.Name, "GodRayFloorSocket") then
			desc:Destroy()
		elseif desc:IsA("PointLight") and (desc.Name == "PortalPointLight" or not pointLight) then
			pointLight = desc
		elseif desc:IsA("ParticleEmitter") and desc.Name == "PortalVortexParticles" then
			vortexEmitter = desc
		elseif desc:IsA("ParticleEmitter") and desc.Name == "PortalManaSparks" then
			manaSparkEmitter = desc
		end
	end

	local volumetricShaft = portalModel:FindFirstChild("VolumetricLightShaft", true) :: BasePart?

	local managed: ManagedPortal = {
		Model = portalModel,
		State = "Closed",
		LeftDoor = buildDoorRecord(leftDoorInst, true, openAngleDeg),
		RightDoor = buildDoorRecord(rightDoorInst, false, openAngleDeg),
		DoorsGroup = doorsGroup,
		VortexGroup = vortexGroup,
		VortexSpinParts = spinParts,
		LightningParts = lightningParts,
		LightningBeams = lightningBeams,
		GodRayBeams = godRayBeams,
		SkyBeams = skyBeams,
		VolumetricShaft = volumetricShaft,
		PointLight = pointLight,
		VortexEmitter = vortexEmitter,
		ManaSparkEmitter = manaSparkEmitter,
		SummonHoldUntil = 0,
	}

	ManagedPortals[portalModel] = managed
	portalModel.Destroying:Connect(function()
		ManagedPortals[portalModel] = nil
	end)

	-- Initialize in Closed idle state (doors shut with glowing vertical seam, sky beacon visible)
	PortalEffectController.SetState(portalModel, "Closed", true)
	return managed
end

local function animateDoorLeaf(record: DoorLeafRecord?, targetAlpha: number, instant: boolean?)
	if not record then
		return
	end
	if record.ActiveTween then
		record.ActiveTween:Cancel()
		record.ActiveTween = nil
	end
	if instant then
		record.AlphaValue.Value = targetAlpha
		if record.HingeCF and record.RelToHinge then
			setInstancePivot(
				record.Instance,
				(record.HingeCF * CFrame.Angles(0, record.OpenAngleRad * targetAlpha, 0)) * record.RelToHinge
			)
		else
			setInstancePivot(record.Instance, record.ClosedCF:Lerp(record.OpenCF, targetAlpha))
		end
	else
		local info = if targetAlpha > 0.5 then OPEN_TWEEN_INFO else CLOSE_TWEEN_INFO
		local tween = TweenService:Create(record.AlphaValue, info, { Value = targetAlpha })
		record.ActiveTween = tween
		tween:Play()
	end
end

function PortalEffectController.SetState(portalModel: Model, newState: PortalState, instant: boolean?)
	local managed = ManagedPortals[portalModel] or PortalEffectController.BindPortal(portalModel)
	if not managed then
		return
	end
	if managed.State == newState and not instant then
		return
	end

	managed.State = newState
	portalModel:SetAttribute("PortalState", newState)
	local isActive = (newState == "Active")
	local targetAlpha = if isActive then 1.0 else 0.0
	if isActive and not instant then
		AudioManager.Play3D("VoidRiftCrack", portalModel:GetPivot().Position, nil, 0.85)
	end

	-- 1. Swing Hinged Doors (or toggle combined closed doors mesh if unsplit)
	if managed.LeftDoor or managed.RightDoor then
		animateDoorLeaf(managed.LeftDoor, targetAlpha, instant)
		animateDoorLeaf(managed.RightDoor, targetAlpha, instant)
		if managed.DoorsGroup then
			local centerSeam = managed.DoorsGroup:FindFirstChild("CenterSeamNeon", true)
			if centerSeam and centerSeam:IsA("BasePart") then
				centerSeam.LocalTransparencyModifier = if isActive then 1 else 0
			end
		end
	elseif managed.DoorsGroup then
		setHierarchyTransparency(managed.DoorsGroup, if isActive then 1 else 0)
	end

	-- 2. Reveal / Dim Recessed Vortex Plane (keep BackingWallShield, VortexBeamHost & RuneRing carrier untouched)
	if managed.VortexGroup then
		setHierarchyTransparency(
			managed.VortexGroup,
			if isActive then 0 else 0.65,
			{ BackingWallShield = true, VortexBeamHost = true, Portal_RuneRing_Disc = true }
		)
		for _, desc in ipairs(managed.VortexGroup:GetDescendants()) do
			if desc:IsA("ImageLabel") and desc.Name == "RuneHaloImage" then
				desc.ImageTransparency = if isActive then 0.0 else 0.85
			end
		end
	end
	for _, rec in ipairs(managed.LightningBeams) do
		if rec.Beam.Parent then
			rec.Beam.Enabled = isActive
		end
	end

	-- 3. Particle Emitters & PointLight Intensity (keep particles off while Closed so nothing pokes through doors)
	if managed.VortexEmitter then
		managed.VortexEmitter.Enabled = isActive
		managed.VortexEmitter.Rate = if isActive then 12 else 0
	end
	if managed.ManaSparkEmitter then
		managed.ManaSparkEmitter.Enabled = isActive
		managed.ManaSparkEmitter.Rate = if isActive then 18 else 0
	end
	if managed.PointLight then
		local goalBrightness = if isActive then 4.2 else 1.8
		local goalRange = if isActive then 44 else 26
		local goalColor = if isActive then COLOR_CYAN_VORTEX else COLOR_RUNE_GLOW
		if instant then
			managed.PointLight.Brightness = goalBrightness
			managed.PointLight.Range = goalRange
			managed.PointLight.Color = goalColor
		else
			TweenService:Create(managed.PointLight, LIGHT_TWEEN_INFO, {
				Brightness = goalBrightness,
				Range = goalRange,
				Color = goalColor,
			}):Play()
		end
	end

	-- 4. Outward God-Ray Beams removed to prevent intersecting white light shafts
	for _, beam in ipairs(managed.GodRayBeams) do
		beam.Enabled = false
	end

	-- 5. Ensure any legacy exterior sky-beam column or shaft is hidden
	for _, skyBeam in ipairs(managed.SkyBeams) do
		skyBeam.Enabled = false
	end
	if managed.VolumetricShaft then
		managed.VolumetricShaft.Transparency = 1
	end
end

function PortalEffectController.TriggerSummonBurst(portalModel: Model?, rarityTier: number?)
	local targetModel = portalModel
	if not targetModel then
		for model in pairs(ManagedPortals) do
			targetModel = model
			break
		end
	end
	if not targetModel then
		return
	end

	local managed = ManagedPortals[targetModel] or PortalEffectController.BindPortal(targetModel)
	if not managed then
		return
	end

	managed.SummonHoldUntil = os.clock() + 6.0
	PortalEffectController.SetState(targetModel, "Active", false)
	local isHighRarity = (rarityTier or 1) >= 5
	AudioManager.Play3D(if isHighRarity then "SummonBurstJackpot" else "SummonBurstRare", targetModel:GetPivot().Position, nil, 0.85)

	if managed.VortexEmitter then
		managed.VortexEmitter:Emit(35)
	end
	if managed.ManaSparkEmitter then
		managed.ManaSparkEmitter:Emit(28)
	end
	if managed.PointLight then
		local isHighTier = (rarityTier or 1) >= 5
		managed.PointLight.Color = if isHighTier then COLOR_LEGENDARY_GOLD else COLOR_CYAN_VORTEX
		managed.PointLight.Brightness = 7.5
		managed.PointLight.Range = 56
		TweenService:Create(managed.PointLight, TweenInfo.new(1.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Brightness = 4.2,
			Range = 44,
			Color = COLOR_CYAN_VORTEX,
		}):Play()
	end
end

function PortalEffectController.Start()
	if Started then
		return
	end
	Started = true

	local localPlayer = Players.LocalPlayer
	local summonCfg = FacilityConfig.FacilityLayout.SummoningPortal
	local openRadius = (summonCfg and summonCfg.ProximityOpenRadius) or 24

	local function scanWorkspaceForPortals(root: Instance)
		for _, desc in ipairs(root:GetDescendants()) do
			if desc:IsA("Model") and (desc.Name == "Building_Summoning" or desc.Name == "SummoningPortal") then
				PortalEffectController.BindPortal(desc)
			end
		end
	end

	local plotsFolder = Workspace:FindFirstChild("WaitingRoomPlots")
	if plotsFolder then
		scanWorkspaceForPortals(plotsFolder)
		plotsFolder.DescendantAdded:Connect(function(desc)
			if desc:IsA("Model") and (desc.Name == "Building_Summoning" or desc.Name == "SummoningPortal") then
				task.defer(function()
					if desc.Parent then
						PortalEffectController.BindPortal(desc)
					end
				end)
			end
		end)
	end

	-- 60 FPS Vortex Swirl, Lightning Flicker & Proximity Door Trigger Loop.
	-- Heartbeat, not RenderStepped: nothing here tracks the camera or a moving character, so it need not hold up the frame
	RunService.Heartbeat:Connect(function(_dt: number)
		if HubPresence.InTower() then return end -- hub-only effect
		local now = os.clock()
		local char = localPlayer and localPlayer.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		local playerPos = hrp and hrp.Position

		for model, managed in pairs(ManagedPortals) do
			if not model.Parent then
				ManagedPortals[model] = nil
				continue
			end

			-- Check proximity to automatically swing open the Gothic doors when the Master approaches
			local rootPart = model.PrimaryPart
			if rootPart and playerPos then
				local dist = (playerPos - rootPart.Position).Magnitude
				local shouldBeActive = (dist <= openRadius) or (now < managed.SummonHoldUntil)
				local desiredState: PortalState = if shouldBeActive then "Active" else "Closed"
				if managed.State ~= desiredState then
					PortalEffectController.SetState(model, desiredState, false)
				end
			end

			-- Animate swirling vortex layers, rotating rune halo & crackling lightning arcs when active or opening
			if managed.State == "Active" or (managed.LeftDoor and managed.LeftDoor.AlphaValue.Value > 0.05) then
				local burstBoost = if now < managed.SummonHoldUntil then 2.4 else 1.0
				for _, spin in ipairs(managed.VortexSpinParts) do
					if spin.Part.Parent then
						if spin.Axis == "Z" then
							spin.Part.CFrame = spin.BaseCF * CFrame.Angles(0, 0, now * spin.Speed * burstBoost)
						else
							spin.Part.CFrame = spin.BaseCF * CFrame.Angles(now * spin.Speed * burstBoost, 0, 0)
						end
					end
				end

				for idx, bolt in ipairs(managed.LightningParts) do
					if bolt.Parent then
						local pulse = math.sin(now * 18.0 + idx * 1.7)
						bolt.Transparency = if pulse > -0.2 then 0.05 else 0.75
					end
				end

				for idx, rec in ipairs(managed.LightningBeams) do
					if rec.Beam.Parent then
						local wave = math.sin(now * 11.0 + idx * 2.1)
						local crackle = math.sin(now * 23.0 + idx * 3.7)
						rec.Beam.Enabled = (crackle > -0.35) or (now < managed.SummonHoldUntil)
						rec.Beam.CurveSize0 = rec.BaseCurve0 + wave * 0.65
						rec.Beam.CurveSize1 = rec.BaseCurve1 - wave * 0.55
					end
				end
			end
		end
	end)
end

_G.PortalEffectController = PortalEffectController

return PortalEffectController
