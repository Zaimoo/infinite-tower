--!strict
-- StarterPlayerScripts/UI/Settings/SettingsGraphicsEngine.luau
-- Universal graphics, camera, lighting, and post-processing engine for Infinite Towers.
-- Implements live real-time bindings:
-- 1. Camera FOV with CurrentCamera reconnection guard
-- 2. Lighting Brightness + dedicated SettingsBrightnessCC ColorCorrectionEffect
-- 3. Global Dynamic Shadows + Workspace PointLight/SpotLight/SurfaceLight toggle
-- 4. Bloom & Glow Effects across all Lighting bloom/sunrays/DoF effects
-- 5. Colour FX: the scene's own colour grade, and (through HubLightingController) Atmosphere density/haze
-- 6. Dynamic Glass Blur (SettingsGlassBlur) with smooth 0.18s open/close tweens

local Lighting = game:GetService("Lighting")
local TweenService = game:GetService("TweenService")

local SettingsGraphicsEngine = {}

local currentFOV = 70
-- Degrees the tower cameras (TowerNavigationCamera, SquadCommandCamera) add on top of the player's FOV
-- setting. The guard below keeps the camera at currentFOV, so anything else writing FieldOfView is
-- reverted; cinematic lens changes go through setCinematicFov instead.
local cinematicFovOffset = 0
local currentBrightnessAlpha = 0.20
local currentGlobalShadows = true
local currentBloom = true
local currentColorFX = true
local isModalOpen = false

local isInitialized = false
local isSettingFOV = false

local brightnessCC: ColorCorrectionEffect
local glassBlur: BlurEffect

-- Weak keys: every light that ever enters Workspace lands here (weapon glows on each hero rebuild, VFX,
-- tower rooms). A strong table kept each destroyed one alive until the next shadow toggle.
local trackedLights: { [Light]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function ensureEffect<T>(className: string, name: string): T
	local found = Lighting:FindFirstChild(name)
	if found and found.ClassName == className then
		return found :: any
	end
	if found then found:Destroy() end
	local inst = Instance.new(className)
	inst.Name = name
	inst.Parent = Lighting
	return inst :: any
end

-- The hub/tower colour grade (TowerStormColorCorrection and the like). The Settings menu's own effects and the
-- HUD's modal focus effect are excluded: force-enabling ModalFocusColorCorrection left its extra contrast on
-- the screen after every popup closed.
local function isSceneGrade(effect: Instance): boolean
	return string.sub(effect.Name, 1, 8) ~= "Settings" and string.sub(effect.Name, 1, 10) ~= "ModalFocus"
end

local function applyLightShadow(light: Light)
	if light:GetAttribute("OrigShadows") == nil then
		light:SetAttribute("OrigShadows", light.Shadows)
	end
	light.Shadows = currentGlobalShadows and (light:GetAttribute("OrigShadows") == true)
end

local function targetFov(): number
	return math.clamp(currentFOV + cinematicFovOffset, 20, 120)
end

function SettingsGraphicsEngine.updateFOV(fov: number)
	currentFOV = math.clamp(fov, 50, 100)
	local cam = workspace.CurrentCamera
	if cam then
		isSettingFOV = true
		cam.FieldOfView = targetFov()
		isSettingFOV = false
	end
end

-- Adds `offset` degrees to the player's FOV (0 clears it). Called every frame by the tower cameras.
function SettingsGraphicsEngine.setCinematicFov(offset: number)
	cinematicFovOffset = math.clamp(offset, -30, 30)
	local cam = workspace.CurrentCamera
	if cam then
		isSettingFOV = true
		cam.FieldOfView = targetFov()
		isSettingFOV = false
	end
end

function SettingsGraphicsEngine.updateBrightness(sliderAlpha: number)
	currentBrightnessAlpha = math.clamp(sliderAlpha, 0, 1)

	local targetBrightness: number
	local targetCCBrightness: number

	if currentBrightnessAlpha <= 0.20 then
		local t = currentBrightnessAlpha / 0.20
		targetBrightness = 0.2 + t * (1.65 - 0.2)
		targetCCBrightness = -0.18 + t * 0.18
	else
		local t = (currentBrightnessAlpha - 0.20) / 0.80
		targetBrightness = 1.65 + t * (4.5 - 1.65)
		targetCCBrightness = t * 0.22
	end

	Lighting.Brightness = targetBrightness
	if brightnessCC then
		brightnessCC.Brightness = targetCCBrightness
		brightnessCC.Enabled = true
	end
end

function SettingsGraphicsEngine.updateDynamicShadows(enabled: boolean)
	currentGlobalShadows = enabled
	Lighting.GlobalShadows = enabled

	for light, _ in pairs(trackedLights) do
		if light.Parent then
			applyLightShadow(light)
		else
			trackedLights[light] = nil
		end
	end
end

function SettingsGraphicsEngine.updateBloom(enabled: boolean)
	currentBloom = enabled

	for _, child in ipairs(Lighting:GetChildren()) do
		if (child:IsA("BloomEffect") or child:IsA("DepthOfFieldEffect"))
			and child.Name ~= "SettingsGlassBlur" then
			child.Enabled = enabled
		elseif child:IsA("SunRaysEffect") then
			child.Enabled = false
			child.Intensity = 0
			child:Destroy()
		end
	end
end

function SettingsGraphicsEngine.updateColorCorrection(enabled: boolean)
	currentColorFX = enabled

	for _, child in ipairs(Lighting:GetChildren()) do
		if child:IsA("ColorCorrectionEffect") and isSceneGrade(child) then
			child.Enabled = enabled
		end
	end

	-- The Atmosphere belongs to HubLightingController, which sets it for where the player stands and thins it
	-- while this is off. Restoring a density captured here once brought back a stale value: one saved near the
	-- tower came back as a thick black haze in the hub after Max Performance -> Cinematic.
	Lighting:SetAttribute("SettingsColorFX", enabled)
end

function SettingsGraphicsEngine.setGlassBlur(isOpen: boolean)
	isModalOpen = isOpen
	if not glassBlur then return end

	local targetSize = if isOpen then 10 else 0
	if isOpen then
		glassBlur.Enabled = true
	end

	local tween = TweenService:Create(
		glassBlur,
		TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = targetSize }
	)
	tween.Completed:Connect(function()
		if not isModalOpen and glassBlur then
			glassBlur.Enabled = false
		end
	end)
	tween:Play()
end

function SettingsGraphicsEngine.init()
	if isInitialized then return end
	isInitialized = true

	brightnessCC = ensureEffect("ColorCorrectionEffect", "SettingsBrightnessCC")
	brightnessCC.Name = "SettingsBrightnessCC"
	brightnessCC.Brightness = 0.0
	brightnessCC.Enabled = true

	-- No bloom of its own: the hub presets' TowerStormBloom is the only bloom, and the Bloom toggle switches it.
	-- A second bloom here doubled the glow on every neon surface.
	local oldBloom = Lighting:FindFirstChild("SettingsLocalBloom")
	if oldBloom then
		oldBloom:Destroy()
	end

	-- No extra grade of its own either: SettingsLocalColor stacked contrast on top of the preset, so the game
	-- looked harsher than the place in Edit mode.
	local oldColor = Lighting:FindFirstChild("SettingsLocalColor")
	if oldColor then
		oldColor:Destroy()
	end

	glassBlur = ensureEffect("BlurEffect", "SettingsGlassBlur")
	glassBlur.Size = 0
	glassBlur.Enabled = false

	-- Track lights in Workspace
	local function checkLight(inst: Instance)
		if inst:IsA("PointLight") or inst:IsA("SpotLight") or inst:IsA("SurfaceLight") then
			trackedLights[inst] = true
			applyLightShadow(inst)
		end
	end

	for _, desc in ipairs(workspace:GetDescendants()) do
		checkLight(desc)
	end

	workspace.DescendantAdded:Connect(checkLight)

	-- Camera guard for FOV
	local function bindCamera(cam: Camera)
		cam.FieldOfView = targetFov()
		cam:GetPropertyChangedSignal("FieldOfView"):Connect(function()
			if not isSettingFOV and math.abs(cam.FieldOfView - targetFov()) > 0.01 then
				-- If camera FOV changed externally (e.g. respawn or teleport), re-assert the target FOV
				isSettingFOV = true
				cam.FieldOfView = targetFov()
				isSettingFOV = false
			end
		end)
	end

	if workspace.CurrentCamera then
		bindCamera(workspace.CurrentCamera)
	end

	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		if workspace.CurrentCamera then
			bindCamera(workspace.CurrentCamera)
		end
	end)
end

return SettingsGraphicsEngine
