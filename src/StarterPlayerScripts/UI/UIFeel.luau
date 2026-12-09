--!strict
-- StarterPlayerScripts/UI/UIFeel.luau
-- Game feel for every screen: button hover/press springs, click and hover sounds, haptics,
-- window open pops, screen shake, sparkle bursts, shimmer sweeps and number count-ups.
--   * UIFeelController.client.luau calls UIFeel.WatchGui(PlayerGui), so every GuiButton gets the
--     hover/press spring, a click sound and a UIClick haptic without any per-screen code.
--   * Opt a button out with the attribute NoFeel = true. Buttons that already own a UIScale (the
--     React rail buttons, the Fortress Tree nodes) keep their own spring and only get the sound and
--     haptic; full-screen tap catchers get nothing. FeelSound = "<UIAssets.Sounds key>" swaps the click.
--   * Motion respects GuiService.ReducedMotionEnabled and the in-game Reduce Motion setting:
--     springs, shakes and bursts are dropped, sounds and haptics stay.
-- SoundCatalog sounds play through AudioManager (pooled, preloaded, trimmed to their onset); names
-- only in UIAssets.Sounds play through SoundService.SFX. Both groups follow the Settings SFX slider.
-- An empty asset slot is silent.

local GuiService = game:GetService("GuiService")
local HapticService = game:GetService("HapticService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local IS_STUDIO = RunService:IsStudio()
local UIAssets = require(script.Parent:WaitForChild("UIAssets"))

local SoundCatalog: any = nil
local function getSoundCatalog()
	if SoundCatalog ~= nil then
		return SoundCatalog
	end
	local shared = ReplicatedStorage:FindFirstChild("Shared")
	local cfg = if shared then shared:FindFirstChild("Config") else nil
	local mod = if cfg then cfg:FindFirstChild("SoundCatalog") else nil
	if mod and mod:IsA("ModuleScript") then
		SoundCatalog = require(mod)
	end
	return SoundCatalog
end

local UIFeel = {}

local HOVER_SCALE = 1.035
local PRESS_SCALE = 0.92
local HOVER_SFX_GAP = 0.10 -- seconds; sweeping the mouse over a grid must not machine-gun

local SPRING_OUT = TweenInfo.new(0.24, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local SPRING_IN = TweenInfo.new(0.07, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local HOVER_IN = TweenInfo.new(0.14, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

--============================================================================
-- MOTION PREFERENCE
--============================================================================

function UIFeel.ReducedMotion(): boolean
	local ok, on = pcall(function() return (GuiService :: any).ReducedMotionEnabled end)
	if ok and on == true then return true end
	local player = Players.LocalPlayer
	return player ~= nil and player:GetAttribute("Settings_ReduceMotion") == true
end

--============================================================================
-- SOUND
--============================================================================

local sfxGroup: SoundGroup? = nil
local function group(): SoundGroup
	if sfxGroup and sfxGroup.Parent then return sfxGroup end
	local existing = SoundService:FindFirstChild("SG_SFX") or SoundService:FindFirstChild("SFX")
	if existing and existing:IsA("SoundGroup") then
		sfxGroup = existing
		return existing
	end
	-- SettingsAudioEngine binds SG_SFX (with SFX fallback), so creating SG_SFX keeps sliders in sync.
	local g = Instance.new("SoundGroup")
	g.Name = "SG_SFX"
	g.Volume = 0.65
	g.Parent = SoundService
	sfxGroup = g
	return g
end

local uiSfxCooldowns: { [string]: number } = {}

-- AudioManager (StarterPlayerScripts/Audio) plays catalog sounds from its warm pool, trimmed to
-- their onset and dropped rather than played late. Required lazily so UIFeel loads without it.
local audioManager: any = nil
local function getAudioManager(): any
	if audioManager then return audioManager end
	local audioFolder = script.Parent.Parent:FindFirstChild("Audio")
	local mod = if audioFolder then audioFolder:FindFirstChild("AudioManager") else nil
	if mod and mod:IsA("ModuleScript") then
		local ok, result = pcall(require, mod)
		if ok then audioManager = result end
	end
	return audioManager
end

-- Plays a SoundCatalog / UIAssets.Sounds entry. `pitch` (default 1) lets a sequence climb, e.g. star
-- ticks. `volume` is the absolute volume and replaces the entry's own.
function UIFeel.Sfx(name: string, pitch: number?, volume: number?)
	local cat = getSoundCatalog()
	local def = if cat then cat.Get(name) else nil
	local manager = if def then getAudioManager() else nil
	if def and manager then
		local scale = if volume and def.Volume and def.Volume > 0 then volume / def.Volume else nil
		manager.Play2D(name, pitch, scale)
		return
	end
	-- Nothing sounds behind the join loading screen (AudioManager applies the same rule).
	local audio = getAudioManager()
	if audio and audio.IsClientReady and not audio.IsClientReady() then return end

	if def and def.Cooldown then
		local now = os.clock()
		if (now - (uiSfxCooldowns[name] or 0)) < def.Cooldown then
			return
		end
		uiSfxCooldowns[name] = now
	end

	local id: string? = nil
	local startAt = 0
	if cat and def and cat.Resolve then
		id, startAt = cat.Resolve(def, IS_STUDIO)
	end
	if type(id) ~= "string" or id == "" then
		id = (UIAssets.Sounds :: any)[name]
		startAt = 0
	end
	if type(id) ~= "string" or id == "" then return end

	local targetVol = volume or (def and def.Volume) or 0.6
	local targetPitch = pitch or (def and def.Pitch) or 1

	local s = Instance.new("Sound")
	s.Name = "UISfx_" .. name
	s.SoundId = id
	s.PlaybackSpeed = math.clamp(targetPitch, 0.2, 3.0)
	if startAt > 0 then
		s.PlaybackRegionsEnabled = true
		s.PlaybackRegion = NumberRange.new(startAt, 1e4)
	end
	s:SetAttribute("AudioCategory", "SFX")
	s.SoundGroup = group()
	s:SetAttribute("OrigVolume", targetVol)
	s.Volume = targetVol
	s.Parent = SoundService

	local destroyed = false
	local function cleanup()
		if destroyed then return end
		destroyed = true
		if s.Parent then
			s:Destroy()
		end
	end

	s.Ended:Once(cleanup)
	s:Play()

	local maxDur = def and def.MaxDuration
	if type(maxDur) == "number" and maxDur > 0 then
		local fadeOut = math.clamp((def and def.FadeOutSeconds) or 0.15, 0, maxDur * 0.5)
		local fadeDelay = math.max(0.02, maxDur - fadeOut)
		task.delay(fadeDelay, function()
			if destroyed or not s.Parent then return end
			if fadeOut > 0.03 and s.IsPlaying then
				local tw = TweenService:Create(
					s,
					TweenInfo.new(fadeOut, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
					{ Volume = 0 }
				)
				tw:Play()
			end
			task.delay(fadeOut + 0.04, cleanup)
		end)
		task.delay(maxDur + 3, cleanup)
	else
		task.delay(6, cleanup)
	end
end

--============================================================================
-- HAPTICS
--============================================================================

-- HapticEffect (mobile + gamepad) when the engine has it, with HapticService gamepad motor support.
-- kind: "Hover" | "Press" | "Click" | "Tab" | "Tick" | "Notify" | "Deny" | "Error" | "Charge" | "Impact"
local effects: { [string]: any } = {}
local EFFECT_TYPE: { [string]: string } = {
	Hover = "UIHover",
	Press = "UIHover",
	Click = "UIClick",
	Tab = "UIClick",
	Tick = "UIClick",
	Notify = "UINotification",
	Deny = "UINotification",
	Error = "UINotification",
	Charge = "UINotification",
	Impact = "GameplayExplosion",
}

local function hapticEffect(kind: string): any
	if effects[kind] ~= nil then return effects[kind] or nil end
	local typeName = EFFECT_TYPE[kind] or "UIClick"
	local ok, effect = pcall(function()
		local h = Instance.new("HapticEffect" :: any) :: any
		h.Type = (Enum :: any).HapticEffectType[typeName]
		h.Looped = false
		h.Parent = SoundService
		return h
	end)
	effects[kind] = if ok then effect else false
	return if ok then effect else nil
end

local function playEffectOnce(kind: string): boolean
	local effect = hapticEffect(kind)
	if not effect then return false end
	local ok = pcall(function()
		if effect.Stop then
			effect:Stop()
		end
		effect:Play()
	end)
	return ok
end

local MOTOR: { [string]: { Strength: number, Duration: number, Large: boolean? } } = {
	Hover = { Strength = 0.08, Duration = 0.035 },
	Press = { Strength = 0.14, Duration = 0.04 },
	Click = { Strength = 0.28, Duration = 0.055 },
	Tab = { Strength = 0.20, Duration = 0.045 },
	Tick = { Strength = 0.18, Duration = 0.04 },
	Notify = { Strength = 0.45, Duration = 0.09 },
	Deny = { Strength = 0.65, Duration = 0.065, Large = true },
	Error = { Strength = 0.65, Duration = 0.065, Large = true },
	Charge = { Strength = 0.35, Duration = 0.14 },
	Impact = { Strength = 1.0, Duration = 0.34, Large = true },
}
local motorToken = 0

local function pulseGamepadMotor(strength: number, duration: number, large: boolean?)
	local pad = Enum.UserInputType.Gamepad1
	if UserInputService.PreferredInput ~= Enum.PreferredInput.Gamepad then return end
	local motor = if large then Enum.VibrationMotor.Large else Enum.VibrationMotor.Small
	if not HapticService:IsVibrationSupported(pad) then return end
	if not HapticService:IsMotorSupported(pad, motor) then
		motor = Enum.VibrationMotor.Small
		if not HapticService:IsMotorSupported(pad, motor) then return end
	end
	motorToken += 1
	local token = motorToken
	HapticService:SetMotor(pad, motor, strength)
	task.delay(duration, function()
		if motorToken == token then HapticService:SetMotor(pad, motor, 0) end
	end)
end

function UIFeel.Haptic(kind: string)
	-- Double-buzz tactile pattern for refusals ("Not enough Gems", locked actions, etc.)
	if kind == "Deny" or kind == "Error" then
		local played = playEffectOnce("Deny")
		if not played then
			pulseGamepadMotor(0.65, 0.06, true)
		end
		task.delay(0.095, function()
			local played2 = playEffectOnce("Deny")
			if not played2 then
				pulseGamepadMotor(0.50, 0.08, true)
			end
		end)
		return
	end

	-- Rising dual-tap for summon/ritual charge start
	if kind == "Charge" then
		local played = playEffectOnce("Tick")
		if not played then
			pulseGamepadMotor(0.28, 0.08, false)
		end
		task.delay(0.11, function()
			local played2 = playEffectOnce("Notify")
			if not played2 then
				pulseGamepadMotor(0.48, 0.12, true)
			end
		end)
		return
	end

	local played = playEffectOnce(kind)
	if played then
		-- On Gamepad, HapticEffect already handles rumble on modern clients; keep motor fallback for older/unrouted pads.
		return
	end
	local spec = MOTOR[kind] or MOTOR.Click
	pulseGamepadMotor(spec.Strength, spec.Duration, spec.Large)
end

--============================================================================
-- TWEENS
--============================================================================

function UIFeel.Tween(obj: Instance, t: number, props: { [string]: any }, style: Enum.EasingStyle?, dir: Enum.EasingDirection?): Tween
	local tw = TweenService:Create(obj, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
	tw:Play()
	return tw
end

-- The object's UIScale, created on first use.
function UIFeel.Scale(obj: GuiObject): UIScale
	local s = obj:FindFirstChildOfClass("UIScale")
	if s then return s end
	local n = Instance.new("UIScale")
	n.Name = "FeelScale"
	n.Parent = obj
	return n
end

-- A quick "boing": overshoot then settle. Use on badges, counters, freshly-added items.
function UIFeel.Pop(obj: GuiObject, amount: number?)
	if UIFeel.ReducedMotion() then return end
	local s = UIFeel.Scale(obj)
	s.Scale = 1 + (amount or 0.18)
	TweenService:Create(s, SPRING_OUT, { Scale = 1 }):Play()
end

-- Grow in from `from` (default 0) with an overshoot. Used for the 10x grid and new cards.
function UIFeel.PopIn(obj: GuiObject, from: number?, t: number?)
	local s = UIFeel.Scale(obj)
	if UIFeel.ReducedMotion() then s.Scale = 1 return end
	s.Scale = from or 0
	UIFeel.Tween(s, t or 0.28, { Scale = 1 }, Enum.EasingStyle.Back)
end

-- Rotational wobble, for refusals ("not enough Gems") and heavy impacts.
function UIFeel.Shake(obj: GuiObject, degrees: number?, duration: number?)
	if UIFeel.ReducedMotion() then return end
	local amp, dur = degrees or 3, duration or 0.35
	local base = obj:GetAttribute("FeelBaseRotation") :: number?
	if base == nil then
		base = obj.Rotation
		obj:SetAttribute("FeelBaseRotation", base)
	end
	local token = ((obj:GetAttribute("FeelShakeToken") :: number?) or 0) + 1
	obj:SetAttribute("FeelShakeToken", token)
	local t0 = os.clock()
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function()
		if obj:GetAttribute("FeelShakeToken") ~= token then
			conn:Disconnect()
			return
		end
		local t = os.clock() - t0
		if t >= dur or not obj.Parent then
			conn:Disconnect()
			obj.Rotation = base :: number
			obj:SetAttribute("FeelBaseRotation", nil)
			return
		end
		local k = 1 - t / dur
		obj.Rotation = (base :: number) + math.sin(t * 60) * amp * k
	end)
end

-- Horizontal spring-damped X jiggle (the universal tactile "nope!" shake) without drifting Position.
function UIFeel.HorizontalShake(obj: GuiObject, pixels: number?, duration: number?)
	if UIFeel.ReducedMotion() then return end
	local amp, dur = pixels or 9, duration or 0.32
	local basePos = obj:GetAttribute("FeelBasePos") :: UDim2?
	if basePos == nil then
		basePos = obj.Position
		obj:SetAttribute("FeelBasePos", basePos)
	end
	local token = ((obj:GetAttribute("FeelHShakeToken") :: number?) or 0) + 1
	obj:SetAttribute("FeelHShakeToken", token)
	local t0 = os.clock()
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function()
		if obj:GetAttribute("FeelHShakeToken") ~= token then
			conn:Disconnect()
			return
		end
		local t = os.clock() - t0
		if t >= dur or not obj.Parent then
			conn:Disconnect()
			if obj.Parent then
				obj.Position = basePos :: UDim2
				obj:SetAttribute("FeelBasePos", nil)
			end
			return
		end
		local k = (1 - t / dur) ^ 1.3
		local dx = math.round(math.sin(t * 58) * amp * k)
		local bp = basePos :: UDim2
		obj.Position = UDim2.new(bp.X.Scale, bp.X.Offset + dx, bp.Y.Scale, bp.Y.Offset)
	end)
end

-- Transient rounded colour wash + border pulse inside `obj` (e.g. crimson deny flash or gold pulse).
function UIFeel.FlashOverlay(obj: GuiObject, color: Color3, duration: number?, peakAlpha: number?)
	if not obj.Parent then return end
	local dur = duration or 0.34
	local startTrans = math.clamp(1 - (peakAlpha or 0.42), 0.1, 0.95)
	local existing = obj:FindFirstChild("FeelFlashOverlay")
	if existing then existing:Destroy() end
	local overlay = Instance.new("Frame")
	overlay.Name = "FeelFlashOverlay"
	overlay.BackgroundColor3 = color
	overlay.BackgroundTransparency = startTrans
	overlay.BorderSizePixel = 0
	overlay.Size = UDim2.fromScale(1, 1)
	overlay.ZIndex = obj.ZIndex + 12
	overlay.Active = false
	overlay.Parent = obj
	local corner = obj:FindFirstChildOfClass("UICorner")
	if corner then
		corner:Clone().Parent = overlay
	end
	local st = Instance.new("UIStroke")
	st.Color = color:Lerp(Color3.new(1, 1, 1), 0.25)
	st.Thickness = 2.4
	st.Transparency = 0.05
	st.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	st.Parent = overlay
	UIFeel.Tween(overlay, dur, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	UIFeel.Tween(st, dur, { Transparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	task.delay(dur + 0.04, function()
		if overlay.Parent then overlay:Destroy() end
	end)
end

-- Expanding tactile light ring inside a button on press/activate.
function UIFeel.Ripple(obj: GuiObject, color: Color3?)
	if UIFeel.ReducedMotion() or not obj.Parent then return end
	local clip = Instance.new("Frame")
	clip.Name = "FeelRippleClip"
	clip.Size = UDim2.fromScale(1, 1)
	clip.BackgroundTransparency = 1
	clip.ClipsDescendants = true
	clip.Active = false
	clip.ZIndex = obj.ZIndex + 6
	clip.Parent = obj
	local corner = obj:FindFirstChildOfClass("UICorner")
	if corner then corner:Clone().Parent = clip end

	local ring = Instance.new("Frame")
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromScale(0.5, 0.5)
	ring.Size = UDim2.fromOffset(18, 18)
	ring.BackgroundColor3 = color or Color3.fromRGB(255, 244, 200)
	ring.BackgroundTransparency = 0.55
	ring.BorderSizePixel = 0
	ring.Active = false
	ring.ZIndex = clip.ZIndex + 1
	ring.Parent = clip
	local rc = Instance.new("UICorner")
	rc.CornerRadius = UDim.new(1, 0)
	rc.Parent = ring

	local maxDim = math.max(obj.AbsoluteSize.X, obj.AbsoluteSize.Y, 120) * 1.45
	UIFeel.Tween(ring, 0.34, { Size = UDim2.fromOffset(maxDim, maxDim), BackgroundTransparency = 1 }, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
	task.delay(0.38, function()
		if clip.Parent then clip:Destroy() end
	end)
end

-- "No": horizontal jiggle, subtle tilt, crimson flash, error sound, double-buzz haptic.
function UIFeel.Deny(obj: GuiObject?)
	if obj then
		UIFeel.HorizontalShake(obj, 9, 0.32)
		UIFeel.Shake(obj, 2.2, 0.26)
		UIFeel.FlashOverlay(obj, Color3.fromRGB(244, 63, 94), 0.38, 0.36)
	end
	UIFeel.Sfx("Error")
	UIFeel.Haptic("Deny")
end

-- Sparkles flying out from `at` (a UDim2 inside `parent`). Drawn frames unless RevealSparkle is uploaded.
function UIFeel.Burst(parent: GuiObject, at: UDim2, color: Color3, count: number?, zIndex: number?, radius: number?)
	if UIFeel.ReducedMotion() then return end
	local n = count or 14
	local r = radius or 180
	local image = UIAssets.Images.RevealSparkle
	for i = 1, n do
		local size = math.random(8, 18)
		local p: GuiObject
		if image ~= "" then
			local img = Instance.new("ImageLabel")
			img.Image = image
			img.ImageColor3 = color
			img.BackgroundTransparency = 1
			p = img
		else
			local f = Instance.new("Frame")
			f.BackgroundColor3 = color:Lerp(Color3.new(1, 1, 1), 0.35)
			f.BorderSizePixel = 0
			f.Rotation = 45
			p = f
		end
		p.Name = "Spark"
		p.AnchorPoint = Vector2.new(0.5, 0.5)
		p.Position = at
		p.Size = UDim2.fromOffset(size, size)
		p.ZIndex = zIndex or 100
		p.Parent = parent
		local angle = (i / n) * math.pi * 2 + math.random() * 0.5
		local dist = r * (0.55 + math.random() * 0.6)
		local life = 0.55 + math.random() * 0.35
		local target = at + UDim2.fromOffset(math.cos(angle) * dist, math.sin(angle) * dist)
		UIFeel.Tween(p, life, { Position = target, Rotation = p.Rotation + math.random(-180, 180), Size = UDim2.fromOffset(2, 2) }, Enum.EasingStyle.Quart)
		UIFeel.Tween(p, life, { BackgroundTransparency = 1, ImageTransparency = if p:IsA("ImageLabel") then 1 else nil } :: any, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		task.delay(life + 0.05, function() p:Destroy() end)
	end
end

-- A diagonal light band sweeping across `host` (which should clip, or carry matching corners).
-- Returns a stop function; with `loop` it repeats every `period` seconds until stopped. `gentle` keeps it
-- running under Reduce Motion (a light sweep, not movement: the Store banners use it).
function UIFeel.Shimmer(host: GuiObject, zIndex: number?, loop: boolean?, period: number?, gentle: boolean?): () -> ()
	local band = Instance.new("Frame")
	band.Name = "Shimmer"
	band.BackgroundColor3 = Color3.new(1, 1, 1)
	band.BorderSizePixel = 0
	band.Size = UDim2.fromScale(1, 1)
	band.ZIndex = zIndex or host.ZIndex + 1
	band.Active = false
	band.Parent = host
	local corner = host:FindFirstChildOfClass("UICorner")
	if corner then corner:Clone().Parent = band end
	local grad = Instance.new("UIGradient")
	grad.Rotation = 25
	grad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.42, 1), NumberSequenceKeypoint.new(0.5, 0.55),
		NumberSequenceKeypoint.new(0.58, 1), NumberSequenceKeypoint.new(1, 1),
	})
	grad.Parent = band
	local alive = true
	task.spawn(function()
		repeat
			grad.Offset = Vector2.new(-1, 0)
			if gentle or not UIFeel.ReducedMotion() then
				local tw = UIFeel.Tween(grad, 0.7, { Offset = Vector2.new(1, 0) }, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
				tw.Completed:Wait()
			end
			if loop then task.wait(period or 2.4) end
		until not loop or not alive or not band.Parent
		if not loop then band:Destroy() end
	end)
	return function()
		alive = false
		band:Destroy()
	end
end

-- Counts a label from `from` to `to` (formatted by `fmt`, default "%d").
function UIFeel.CountUp(label: TextLabel, from: number, to: number, duration: number?, fmt: string?)
	local f = fmt or "%d"
	local integer = string.find(f, "%d", 1, true) ~= nil -- "%d" errors on non-integers
	if UIFeel.ReducedMotion() or from == to then
		label.Text = string.format(f, if integer then math.round(to) else to)
		return
	end
	local dur = duration or 0.6
	local t0 = os.clock()
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function()
		local k = math.min(1, (os.clock() - t0) / dur)
		local eased = 1 - (1 - k) ^ 3
		local value = from + (to - from) * eased
		if integer then value = math.round(value) end
		label.Text = string.format(f, value)
		if k >= 1 or not label.Parent then conn:Disconnect() end
	end)
end

--============================================================================
-- WINDOW TRANSITIONS
--============================================================================

-- Every window opens and closes the same way, whoever built it (ModalFit, Kit.Motion, WindowManager
-- and the React WindowScale all call these two):
--   open:  pop from 94% of the resting scale to 100% in 0.2 s, with a small overshoot;
--   close: shrink to 96% in 0.12 s, then hide.
-- Under Reduce Motion both are instant.
local WINDOW_IN = TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local WINDOW_OUT = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.In)

local openTweens: { [UIScale]: Tween } = setmetatable({}, { __mode = "k" }) :: any

function UIFeel.WindowIn(scale: UIScale, rest: number)
	local previous = openTweens[scale]
	if previous then previous:Cancel() end
	if UIFeel.ReducedMotion() then
		scale.Scale = rest
		return
	end
	scale.Scale = rest * 0.94
	local tween = TweenService:Create(scale, WINDOW_IN, { Scale = rest })
	openTweens[scale] = tween
	tween:Play()
	UIFeel.Sfx("WindowOpen", 1, 0.6)
end

-- Sets a window's resting scale, cutting short an open pop still on its way to an old target (a
-- ScreenGui reports a stale size until its first layout after being enabled, so the first fit can be wrong).
function UIFeel.SetWindowScale(scale: UIScale, rest: number)
	local tween = openTweens[scale]
	if tween and tween.PlaybackState == Enum.PlaybackState.Playing then tween:Cancel() end
	openTweens[scale] = nil
	scale.Scale = rest
end

-- Shrinks the window out, runs `done` (which hides or unmounts it), then puts the scale back so the
-- next open starts from the resting scale.
function UIFeel.WindowOut(scale: UIScale, done: () -> ())
	if UIFeel.ReducedMotion() then
		done()
		return
	end
	local rest = scale.Scale
	local tween = TweenService:Create(scale, WINDOW_OUT, { Scale = rest * 0.96 })
	tween.Completed:Once(function()
		done()
		if scale.Parent then scale.Scale = rest end
	end)
	tween:Play()
end

-- Pops a window in whenever it becomes visible. ModalFit.Bind wires this for every fitted window.
-- `target` returns the resting scale.
function UIFeel.BindOpen(root: GuiObject, scale: UIScale, target: () -> number)
	root:GetPropertyChangedSignal("Visible"):Connect(function()
		if root.Visible then UIFeel.WindowIn(scale, target()) end
	end)
end

--============================================================================
-- BUTTON FEEL
--============================================================================

local lastHoverSfx = 0
local attached: { [GuiButton]: boolean } = setmetatable({}, { __mode = "k" }) :: any

-- MouseEnter and SelectionGained also fire when a screen opens or rebuilds under a still cursor, or
-- when code moves the gamepad selection. The hover tick plays only when the player just moved the
-- mouse or pushed a gamepad direction; a tap (touch) gets the click sound alone.
local HOVER_INTENT_WINDOW = 0.25 -- seconds after real pointer or stick movement
local lastMouseMove, lastGamepadNav = -math.huge, -math.huge
local GAMEPAD_NAV_KEYS = {
	[Enum.KeyCode.DPadUp] = true, [Enum.KeyCode.DPadDown] = true,
	[Enum.KeyCode.DPadLeft] = true, [Enum.KeyCode.DPadRight] = true,
	[Enum.KeyCode.Thumbstick1] = true,
}
UserInputService.InputChanged:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseMovement then
		lastMouseMove = os.clock()
	elseif input.KeyCode == Enum.KeyCode.Thumbstick1 and input.Position.Magnitude > 0.5 then
		lastGamepadNav = os.clock()
	end
end)
UserInputService.InputBegan:Connect(function(input)
	if GAMEPAD_NAV_KEYS[input.KeyCode] then
		lastGamepadNav = os.clock()
	end
end)

local function hoverIsIntentional(now: number): boolean
	if UserInputService:GetLastInputType() == Enum.UserInputType.Touch then return false end
	return now - lastMouseMove < HOVER_INTENT_WINDOW or now - lastGamepadNav < HOVER_INTENT_WINDOW
end

-- Full-screen tap catchers (scrims) and huge hit areas get no spring.
local function isCatcher(b: GuiButton): boolean
	local gui = b:FindFirstAncestorOfClass("ScreenGui")
	if not gui then return false end
	local s, a = gui.AbsoluteSize, b.AbsoluteSize
	return s.X > 0 and a.X >= s.X * 0.7 and a.Y >= s.Y * 0.7
end

function UIFeel.Attach(button: GuiButton)
	if attached[button] then return end
	if button:GetAttribute("NoFeel") == true then return end
	attached[button] = true
	button.Activated:Connect(function()
		if isCatcher(button) then return end
		if button:GetAttribute("SuppressClickFeel") == true then return end
		local sound = button:GetAttribute("FeelSound")
		local haptic = button:GetAttribute("FeelHaptic")
		UIFeel.Sfx(if type(sound) == "string" then sound else "Click", 1 + (math.random() - 0.5) * 0.06)
		UIFeel.Haptic(if type(haptic) == "string" then haptic else "Click")
		if button:GetAttribute("FeelRipple") == true then
			UIFeel.Ripple(button)
		end
	end)
	button.Destroying:Connect(function() attached[button] = nil end)
	local hovered, pressed = false, false

	local function playHoverFeedback()
		local now = os.clock()
		if not hoverIsIntentional(now) then return end
		if now - lastHoverSfx >= HOVER_SFX_GAP then
			lastHoverSfx = now
			UIFeel.Sfx("Hover")
		end
		UIFeel.Haptic("Hover")
	end

	-- A button that already owns a UIScale animates itself; it keeps only the sound and haptic.
	if button:FindFirstChildOfClass("UIScale") then
		local function enterSoundOnly()
			if hovered or not button.Active or isCatcher(button) then return end
			hovered = true
			playHoverFeedback()
		end
		local function leaveSoundOnly()
			hovered = false
		end
		button.MouseEnter:Connect(enterSoundOnly)
		button.MouseLeave:Connect(leaveSoundOnly)
		button.SelectionGained:Connect(enterSoundOnly)
		button.SelectionLost:Connect(leaveSoundOnly)
		return
	end
	local scale: UIScale? = nil

	local function getScale(): UIScale
		if scale and scale.Parent then return scale end
		scale = UIFeel.Scale(button)
		return scale :: UIScale
	end
	local function settle(info: TweenInfo)
		if UIFeel.ReducedMotion() then
			getScale().Scale = 1
			return
		end
		local target = if pressed then PRESS_SCALE elseif hovered then HOVER_SCALE else 1
		TweenService:Create(getScale(), info, { Scale = target }):Play()
	end

	local function enter()
		if hovered or not button.Active or isCatcher(button) then return end
		hovered = true
		settle(HOVER_IN)
		playHoverFeedback()
	end
	local function leave()
		if not hovered and not pressed then return end
		hovered, pressed = false, false
		settle(SPRING_OUT)
	end

	button.MouseEnter:Connect(enter)
	button.MouseLeave:Connect(leave)
	button.SelectionGained:Connect(enter)
	button.SelectionLost:Connect(leave)
	button.InputBegan:Connect(function(input)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch
			or (input.KeyCode == Enum.KeyCode.ButtonA and GuiService.SelectedObject == button) then
			if isCatcher(button) then return end
			pressed = true
			settle(SPRING_IN)
			if button:GetAttribute("SuppressClickFeel") ~= true then
				UIFeel.Haptic("Press")
			end
		end
	end)
	button.InputEnded:Connect(function(input)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch or input.KeyCode == Enum.KeyCode.ButtonA then
			if not pressed then return end
			pressed = false
			if t == Enum.UserInputType.Touch then hovered = false end -- no hover state on touch
			settle(SPRING_OUT)
		end
	end)
end

-- Attaches button feel to every GuiButton under `root`, now and as screens build or rebuild.
function UIFeel.WatchGui(root: Instance): RBXScriptConnection
	local function consider(obj: Instance)
		if obj:IsA("GuiButton") then
			-- Deferred: React and the builders add a button's UIScale right after the button itself.
			task.defer(function()
				if obj.Parent then UIFeel.Attach(obj) end
			end)
		end
	end
	for _, d in root:GetDescendants() do consider(d) end
	return root.DescendantAdded:Connect(consider)
end

return UIFeel
