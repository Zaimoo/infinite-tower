--!strict
-- StarterPlayerScripts/UI/Hud/BannerFx.luau
-- Motion and light for the Store's summon banners (ShopPanel). All of it is client-only decoration
-- built from plain Frames and tweens (no asset ids) and runs only while the Store is open. With Reduce
-- Motion on (UIFeel.ReducedMotion) only the light stays: the rail pulse and the shimmer sweeps; motes,
-- sparkles and breathing stop.
--   * Backdrop: drifting diamond motes behind the hero tiles, a soft pulse on the banner's rail,
--     a light band sweeping across the banner every few seconds, and sparkle bursts.
--   * Breathe: a slow scale pulse for one element (the featured hero tile, Spark pick buttons).
--   * Shine: a light band sweeping across one button.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local React = require(ReplicatedStorage:WaitForChild("Packages"):WaitForChild("React"))
local UIFeel = require(script.Parent.Parent:WaitForChild("UIFeel"))

local e = React.createElement
local BannerFx = {}

export type BackdropVariant = "Starfall" | "Mirror" | "Anvil"

-- A banner-sized layer: motes, rail pulse, shimmer, pack-specific ambient art, and checkout charge feedback.
--   Color: mote and sparkle colour. Accent: rail pulse colour. Motes: how many (default 16).
--   Variant: optional pack-theme ambient FX ("Starfall", "Mirror", "Anvil").
--   Charging: when true, intensifies stroke glow & speed while checkout is open.
function BannerFx.Backdrop(props: { Color: Color3, Accent: Color3, Motes: number?, Radius: number?, ZIndex: number?, Variant: BackdropVariant?, Charging: boolean? })
	local hostRef = React.useRef(nil :: Frame?)
	local z = props.ZIndex or 4
	local charging = props.Charging == true
	local variant = props.Variant
	React.useEffect(function()
		local host = hostRef.current
		if not host then return end
		local reduced = UIFeel.ReducedMotion()
		local alive = true

		-- Rail pulse: a bright stroke inside the banner's edge that breathes in and out.
		local stroke = Instance.new("UIStroke")
		stroke.Color = props.Accent
		stroke.Thickness = if charging then 4.2 else 2.5
		stroke.Transparency = if charging then 0.08 else 0.85
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Parent = host
		local pulse = TweenService:Create(
			stroke,
			TweenInfo.new(if charging then 0.45 else 1.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
			{ Transparency = if charging then 0.45 else 0.25 }
		)
		pulse:Play()

		-- Motes: small diamonds rising through the banner on their own drift, fading in and out.
		local motes = {}
		local extras = {}
		local speedMul = if charging then 2.4 else 1.0
		for i = 1, if reduced then 0 else props.Motes or 16 do
			local m = Instance.new("Frame")
			m.Name = "Mote"
			m.AnchorPoint = Vector2.new(0.5, 0.5)
			m.BorderSizePixel = 0
			m.BackgroundColor3 = props.Color:Lerp(Color3.new(1, 1, 1), math.random() * 0.4)
			local size = math.random(4, 9)
			m.Size = UDim2.fromOffset(size, size)
			m.ZIndex = z
			m.Parent = host
			table.insert(motes, { Frame = m, X = math.random(), Phase = math.random(), Speed = (0.04 + math.random() * 0.05) * speedMul,
				Sway = 0.01 + math.random() * 0.02, Spin = (math.random() - 0.5) * 120 * speedMul })
		end

		local astrolabeRing: Frame? = nil
		if variant == "Starfall" and not reduced then
			local ring = Instance.new("Frame")
			ring.Name = "AstrolabeRing"
			ring.AnchorPoint = Vector2.new(0.5, 0.5)
			ring.Position = UDim2.fromScale(0.18, 0.48)
			ring.Size = UDim2.fromOffset(180, 180)
			ring.BackgroundTransparency = 1
			ring.ZIndex = z
			ring.Parent = host
			local rc = Instance.new("UICorner")
			rc.CornerRadius = UDim.new(1, 0)
			rc.Parent = ring
			local rs = Instance.new("UIStroke")
			rs.Color = props.Accent
			rs.Thickness = 1.6
			rs.Transparency = 0.45
			rs.Parent = ring
			astrolabeRing = ring
			table.insert(extras, ring)
		elseif variant == "Mirror" and not reduced then
			local sheen = Instance.new("Frame")
			sheen.Name = "MirrorPrismSheen"
			sheen.AnchorPoint = Vector2.new(0.5, 0.5)
			sheen.Position = UDim2.fromScale(0.5, 0.5)
			sheen.Size = UDim2.fromOffset(240, 620)
			sheen.Rotation = 26
			sheen.BackgroundColor3 = props.Accent
			sheen.BackgroundTransparency = 0.88
			sheen.BorderSizePixel = 0
			sheen.ZIndex = z
			sheen.Parent = host
			table.insert(extras, sheen)
			TweenService:Create(sheen, TweenInfo.new(2.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
				Position = UDim2.fromScale(0.72, 0.45),
				BackgroundTransparency = 0.94,
			}):Play()
		elseif variant == "Anvil" and not reduced then
			local glow = Instance.new("Frame")
			glow.Name = "ForgeCoreGlow"
			glow.AnchorPoint = Vector2.new(0.5, 0.5)
			glow.Position = UDim2.fromScale(0.5, 0.62)
			glow.Size = UDim2.fromOffset(420, 220)
			glow.BackgroundColor3 = props.Color
			glow.BackgroundTransparency = 0.86
			glow.BorderSizePixel = 0
			glow.ZIndex = z
			glow.Parent = host
			local gc = Instance.new("UICorner")
			gc.CornerRadius = UDim.new(1, 0)
			gc.Parent = glow
			table.insert(extras, glow)
			TweenService:Create(glow, TweenInfo.new(1.5, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
				BackgroundTransparency = 0.72,
				Size = UDim2.fromOffset(480, 250),
			}):Play()
		end

		local t0 = os.clock()
		local conn = if reduced then nil else RunService.Heartbeat:Connect(function()
			local t = os.clock() - t0
			for _, mote in motes do
				local progress = (mote.Phase + t * mote.Speed) % 1
				mote.Frame.Position = UDim2.fromScale(mote.X + math.sin(t * 1.3 + mote.Phase * 6) * mote.Sway, 1.02 - progress * 1.04)
				mote.Frame.Rotation = 45 + t * mote.Spin
				mote.Frame.BackgroundTransparency = 1 - math.sin(progress * math.pi) * 0.75
			end
			if astrolabeRing then
				astrolabeRing.Rotation = t * (if charging then 75 else 18)
			end
		end)

		-- A light band across the banner every few seconds.
		local stopShimmer = UIFeel.Shimmer(host, z + 6, true, if charging then 1.2 else 3.6, true)

		if charging and not reduced then
			UIFeel.Burst(host, UDim2.fromScale(0.5, 0.5), props.Accent, 18, z + 7, 160)
		end

		-- Sparkle bursts at random spots over the hero tiles.
		task.spawn(function()
			task.wait(0.6)
			while alive and not reduced and host.Parent do
				UIFeel.Burst(host, UDim2.fromScale(0.15 + math.random() * 0.7, 0.2 + math.random() * 0.4), props.Color, 10, z + 5, 80)
				task.wait((if charging then 0.9 else 2.5) + math.random() * 2)
			end
		end)

		return function()
			alive = false
			if conn then conn:Disconnect() end
			pulse:Cancel()
			stopShimmer()
			stroke:Destroy()
			for _, mote in motes do mote.Frame:Destroy() end
			for _, ex in extras do ex:Destroy() end
		end
	end, { variant :: any, charging :: any })
	local radius = props.Radius or 16
	return e("Frame", { ref = hostRef, Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ClipsDescendants = true, ZIndex = z, Active = false }, {
		Corner = e("UICorner", { CornerRadius = UDim.new(0, radius) }),
	})
end

-- A slow scale pulse on the parent element. Use only where the parent has no other UIScale.
function BannerFx.Breathe(props: { Amount: number?, Period: number? })
	local ref = React.useRef(nil :: UIScale?)
	React.useEffect(function()
		local scale = ref.current
		if not scale or UIFeel.ReducedMotion() then return end
		local tween = TweenService:Create(scale, TweenInfo.new((props.Period or 2.4) / 2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
			{ Scale = 1 + (props.Amount or 0.03) })
		tween:Play()
		return function() tween:Cancel() end
	end, {})
	return e("UIScale", { ref = ref })
end

-- A light band sweeping across the parent button every `Period` seconds.
function BannerFx.Shine(props: { Period: number?, ZIndex: number?, Radius: number? })
	local ref = React.useRef(nil :: Frame?)
	React.useEffect(function()
		local host = ref.current
		if not host then return end
		return UIFeel.Shimmer(host, props.ZIndex or host.ZIndex + 1, true, props.Period or 2.8, true) -- light, kept under Reduce Motion
	end, {})
	return e("Frame", { ref = ref, Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ClipsDescendants = true, ZIndex = props.ZIndex or 9, Active = false }, {
		Corner = e("UICorner", { CornerRadius = UDim.new(0, props.Radius or 12) }),
	})
end

return BannerFx
