--!strict
-- ReplicatedFirst/LoadingScreen/LoadingScreenView.luau
-- Minimal obsidian join loading screen with the centered stickman hero cutout logo and a
-- diagonal curtain wipe-across reveal: a pure black (-39 deg) curtain sweeps in from top-right
-- to bottom-left over the logo until covering the viewport, hides the backdrop, and continues
-- sweeping down-left to uncover the live 3D world and HUD.
-- ReplicatedFirst runs before ReplicatedStorage arrives, so styling tokens and assets live here.

local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local LOGO_IMAGE_ASSET_ID = "rbxassetid://111490026450912" -- clean cutout of stickman_4k.png

local STAGE_COLOR = Color3.fromRGB(10, 10, 12) -- #0A0A0C dark stage contrasting against #000000 curtain
local CURTAIN_COLOR = Color3.fromRGB(0, 0, 0)
local SKIP_BG = Color3.fromRGB(16, 18, 26)
local SKIP_BORDER = Color3.fromRGB(90, 160, 230)
local SKIP_TEXT = Color3.fromRGB(225, 245, 255)
local BAR_TRACK_BG = Color3.fromRGB(18, 22, 32)
local BAR_FILL_LEFT = Color3.fromRGB(68, 148, 236)
local BAR_FILL_RIGHT = Color3.fromRGB(168, 232, 255)
local BAR_MUTED_TEXT = Color3.fromRGB(172, 204, 230)
local INK = Color3.fromRGB(6, 6, 8)
local QUEUE_TITLE = Color3.fromRGB(240, 192, 96)

local DIAGONAL_ANGLE_DEG = -39 -- matches reference video "\" seam (top-right -> bottom-left sweep)
local CURTAIN_OVERSCAN = 1.08 -- brief full-black beat at midpoint before uncovering the world
local CURTAIN_HEIGHT_PAD = 96
local CURTAIN_EDGE_PAD = 16

local DEFAULT_WIPE_DURATION = 0.60
local LOGO_REVEAL_DURATION = 0.22
local BAR_DAMPING_RATE = 10 -- smooth fill follow rate (1/s)

export type View = {
	PreloadTargets: { Instance },
	RevealLogo: (self: View) -> (),
	SetProgress: (self: View, alpha: number, statusText: string?) -> (),
	GetDisplayedProgress: (self: View) -> number,
	ShowSkip: (self: View, onSkip: () -> ()) -> (),
	SetSkipAllowed: (self: View, allowed: boolean) -> (),
	SetQueueStatus: (self: View, visible: boolean, position: number?, total: number?) -> (),
	FadeOut: (self: View, duration: number?) -> (),
	Destroy: (self: View) -> (),
}

local View = {}

local function getViewportSize(stage: Frame): Vector2
	local size = stage.AbsoluteSize
	if size.X > 0 and size.Y > 0 then
		return size
	end
	local camera = workspace.CurrentCamera
	if camera and camera.ViewportSize.X > 0 and camera.ViewportSize.Y > 0 then
		return camera.ViewportSize
	end
	return Vector2.new(1920, 1080)
end

function View.new(playerGui: Instance): View
	local gui = Instance.new("ScreenGui")
	gui.Name = "LoadingScreen"
	gui.DisplayOrder = 10000
	gui.IgnoreGuiInset = true
	gui.ScreenInsets = Enum.ScreenInsets.None
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local stage = Instance.new("Frame")
	stage.Name = "Stage"
	stage.Size = UDim2.fromScale(1, 1)
	stage.Position = UDim2.fromScale(0, 0)
	stage.BackgroundTransparency = 1
	stage.BorderSizePixel = 0
	stage.ClipsDescendants = true
	stage.Parent = gui

	local backdrop = Instance.new("Frame")
	backdrop.Name = "Backdrop"
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.BackgroundColor3 = STAGE_COLOR
	backdrop.BorderSizePixel = 0
	backdrop.ZIndex = 1
	backdrop.Parent = stage

	local logoContainer = Instance.new("Frame")
	logoContainer.Name = "LogoContainer"
	logoContainer.AnchorPoint = Vector2.new(0.5, 0.5)
	logoContainer.Position = UDim2.fromScale(0.5, 0.44)
	logoContainer.Size = UDim2.fromScale(0.32, 0.32)
	logoContainer.SizeConstraint = Enum.SizeConstraint.RelativeYY
	logoContainer.BackgroundTransparency = 1
	logoContainer.ZIndex = 2
	logoContainer.Parent = stage

	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.AspectRatio = 1
	aspect.Parent = logoContainer

	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.MinSize = Vector2.new(136, 136)
	sizeConstraint.MaxSize = Vector2.new(360, 360)
	sizeConstraint.Parent = logoContainer

	local logoScale = Instance.new("UIScale")
	logoScale.Scale = 0.90
	logoScale.Parent = logoContainer

	local logoImage = Instance.new("ImageLabel")
	logoImage.Name = "StickmanLogo"
	logoImage.AnchorPoint = Vector2.new(0.5, 0.5)
	logoImage.Position = UDim2.fromScale(0.5, 0.5)
	logoImage.Size = UDim2.fromScale(1, 1)
	logoImage.BackgroundTransparency = 1
	logoImage.Image = LOGO_IMAGE_ASSET_ID
	logoImage.ScaleType = Enum.ScaleType.Fit
	logoImage.ResampleMode = Enum.ResamplerMode.Default
	logoImage.ImageTransparency = 1
	logoImage.ZIndex = 2
	logoImage.Parent = logoContainer

	-- Pitch-black diagonal curtain that sweeps top-right -> bottom-left over the logo and off-screen
	local curtain = Instance.new("Frame")
	curtain.Name = "DiagonalCurtain"
	curtain.AnchorPoint = Vector2.new(0.5, 0.5)
	curtain.Position = UDim2.fromScale(2, -1)
	curtain.Size = UDim2.fromOffset(100, 100)
	curtain.BackgroundColor3 = CURTAIN_COLOR
	curtain.BorderSizePixel = 0
	curtain.Rotation = DIAGONAL_ANGLE_DEG
	curtain.Visible = false
	curtain.ZIndex = 10
	curtain.Parent = stage

	-- Optional Skip button inside safe area, only shown if loading exceeds SKIP_AFTER seconds
	local skipSafeArea = Instance.new("Frame")
	skipSafeArea.Name = "SkipSafeArea"
	skipSafeArea.AnchorPoint = Vector2.new(0.5, 1)
	skipSafeArea.Position = UDim2.new(0.5, 0, 1, -36)
	skipSafeArea.Size = UDim2.fromOffset(132, 42)
	skipSafeArea.BackgroundTransparency = 1
	skipSafeArea.ZIndex = 5
	skipSafeArea.Parent = stage

	local skip = Instance.new("TextButton")
	skip.Name = "Skip"
	skip.Size = UDim2.fromScale(1, 1)
	skip.BackgroundColor3 = SKIP_BG
	skip.Font = Enum.Font.FredokaOne
	skip.TextSize = 16
	skip.TextColor3 = SKIP_TEXT
	skip.Text = "Skip"
	skip.AutoButtonColor = true
	skip.Selectable = true
	skip.Visible = false
	skip.ZIndex = 5
	skip.Parent = skipSafeArea

	local skipCorner = Instance.new("UICorner")
	skipCorner.CornerRadius = UDim.new(0, 10)
	skipCorner.Parent = skip

	local skipStroke = Instance.new("UIStroke")
	skipStroke.Color = SKIP_BORDER
	skipStroke.Thickness = 1.6
	skipStroke.Transparency = 0.25
	skipStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	skipStroke.Parent = skip

	local skipTextStroke = Instance.new("UIStroke")
	skipTextStroke.Color = INK
	skipTextStroke.Thickness = 1.5
	skipTextStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	skipTextStroke.Parent = skip

	gui.Parent = playerGui

	-- Progress bar & status row positioned cleanly below the logo (hidden while Server Full queue notice is active).
	local progressContainer = Instance.new("Frame")
	progressContainer.Name = "ProgressContainer"
	progressContainer.AnchorPoint = Vector2.new(0.5, 0)
	progressContainer.Position = UDim2.new(0.5, 0, 0.62, 0)
	progressContainer.Size = UDim2.new(0.46, 0, 0, 44)
	progressContainer.BackgroundTransparency = 1
	progressContainer.ZIndex = 5
	progressContainer.Parent = stage

	local progressSize = Instance.new("UISizeConstraint")
	progressSize.MinSize = Vector2.new(200, 44)
	progressSize.MaxSize = Vector2.new(420, 44)
	progressSize.Parent = progressContainer

	local barTrack = Instance.new("Frame")
	barTrack.Name = "BarTrack"
	barTrack.Position = UDim2.fromOffset(0, 0)
	barTrack.Size = UDim2.new(1, 0, 0, 12)
	barTrack.BackgroundColor3 = BAR_TRACK_BG
	barTrack.BackgroundTransparency = 1
	barTrack.BorderSizePixel = 0
	barTrack.ClipsDescendants = true
	barTrack.ZIndex = 5
	barTrack.Parent = progressContainer

	local trackCorner = Instance.new("UICorner")
	trackCorner.CornerRadius = UDim.new(0.5, 0)
	trackCorner.Parent = barTrack

	local trackStroke = Instance.new("UIStroke")
	trackStroke.Color = SKIP_BORDER
	trackStroke.Thickness = 1.5
	trackStroke.Transparency = 1
	trackStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	trackStroke.Parent = barTrack

	local barFill = Instance.new("Frame")
	barFill.Name = "BarFill"
	barFill.Position = UDim2.fromScale(0, 0)
	barFill.Size = UDim2.fromScale(0, 1)
	barFill.BackgroundColor3 = Color3.new(1, 1, 1)
	barFill.BackgroundTransparency = 1
	barFill.BorderSizePixel = 0
	barFill.ClipsDescendants = true
	barFill.ZIndex = 6
	barFill.Parent = barTrack

	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0.5, 0)
	fillCorner.Parent = barFill

	local fillGradient = Instance.new("UIGradient")
	fillGradient.Color = ColorSequence.new(BAR_FILL_LEFT, BAR_FILL_RIGHT)
	fillGradient.Parent = barFill

	local shimmer = Instance.new("Frame")
	shimmer.Name = "Shimmer"
	shimmer.Size = UDim2.fromScale(1, 1)
	shimmer.BackgroundColor3 = Color3.new(1, 1, 1)
	shimmer.BackgroundTransparency = 0.78
	shimmer.BorderSizePixel = 0
	shimmer.ZIndex = 7
	shimmer.Parent = barFill

	local shimmerGradient = Instance.new("UIGradient")
	shimmerGradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.35, 1),
		NumberSequenceKeypoint.new(0.5, 0),
		NumberSequenceKeypoint.new(0.65, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	shimmerGradient.Offset = Vector2.new(-1, 0)
	shimmerGradient.Parent = shimmer

	local statusLabel = Instance.new("TextLabel")
	statusLabel.Name = "StatusLabel"
	statusLabel.Position = UDim2.fromOffset(2, 18)
	statusLabel.Size = UDim2.new(0.74, -2, 0, 22)
	statusLabel.BackgroundTransparency = 1
	statusLabel.Font = Enum.Font.FredokaOne
	statusLabel.TextSize = 15
	statusLabel.TextColor3 = BAR_MUTED_TEXT
	statusLabel.TextTransparency = 1
	statusLabel.TextXAlignment = Enum.TextXAlignment.Left
	statusLabel.TextTruncate = Enum.TextTruncate.AtEnd
	statusLabel.Text = "Connecting to world..."
	statusLabel.ZIndex = 5
	statusLabel.Parent = progressContainer

	local statusStroke = Instance.new("UIStroke")
	statusStroke.Color = INK
	statusStroke.Thickness = 1.5
	statusStroke.Transparency = 1
	statusStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	statusStroke.Parent = statusLabel

	local percentLabel = Instance.new("TextLabel")
	percentLabel.Name = "PercentLabel"
	percentLabel.AnchorPoint = Vector2.new(1, 0)
	percentLabel.Position = UDim2.new(1, -2, 0, 18)
	percentLabel.Size = UDim2.new(0.26, -2, 0, 22)
	percentLabel.BackgroundTransparency = 1
	percentLabel.Font = Enum.Font.FredokaOne
	percentLabel.TextSize = 15
	percentLabel.TextColor3 = SKIP_TEXT
	percentLabel.TextTransparency = 1
	percentLabel.TextXAlignment = Enum.TextXAlignment.Right
	percentLabel.Text = "0%"
	percentLabel.ZIndex = 5
	percentLabel.Parent = progressContainer

	local percentStroke = Instance.new("UIStroke")
	percentStroke.Color = INK
	percentStroke.Thickness = 1.5
	percentStroke.Transparency = 1
	percentStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	percentStroke.Parent = percentLabel

	-- "Server full" status under the logo, shown while the player waits in the plot queue.
	local queueStatus = Instance.new("Frame")
	queueStatus.Name = "QueueStatus"
	queueStatus.AnchorPoint = Vector2.new(0.5, 0)
	queueStatus.Position = UDim2.new(0.5, 0, 0.5, 0)
	queueStatus.Size = UDim2.new(0.92, 0, 0, 76)
	queueStatus.BackgroundTransparency = 1
	queueStatus.Visible = false
	queueStatus.ZIndex = 5
	queueStatus.Parent = stage
	local queueWidth = Instance.new("UISizeConstraint")
	queueWidth.MaxSize = Vector2.new(560, 76)
	queueWidth.Parent = queueStatus

	local queueTitle = Instance.new("TextLabel")
	queueTitle.Name = "Title"
	queueTitle.BackgroundTransparency = 1
	queueTitle.Size = UDim2.new(1, 0, 0, 34)
	queueTitle.Font = Enum.Font.FredokaOne
	queueTitle.TextSize = 28
	queueTitle.TextColor3 = QUEUE_TITLE
	queueTitle.Text = "SERVER FULL"
	queueTitle.ZIndex = 5
	queueTitle.Parent = queueStatus
	local titleStroke = Instance.new("UIStroke")
	titleStroke.Color = INK
	titleStroke.Thickness = 2
	titleStroke.Parent = queueTitle

	local queueDetail = Instance.new("TextLabel")
	queueDetail.Name = "Detail"
	queueDetail.BackgroundTransparency = 1
	queueDetail.Position = UDim2.fromOffset(0, 40)
	queueDetail.Size = UDim2.new(1, 0, 0, 26)
	queueDetail.Font = Enum.Font.FredokaOne
	queueDetail.TextSize = 18
	queueDetail.TextColor3 = SKIP_TEXT
	queueDetail.Text = ""
	queueDetail.TextWrapped = true
	queueDetail.ZIndex = 5
	queueDetail.Parent = queueStatus
	local detailStroke = Instance.new("UIStroke")
	detailStroke.Color = INK
	detailStroke.Thickness = 1.5
	detailStroke.Parent = queueDetail

	-- Keeps the progress bar and queue notice tucked below the logo on every aspect ratio,
	-- staying safely above the Skip button even on compact landscape phones.
	local function placeUnderLogo()
		local vp = getViewportSize(stage)
		local logoBottom = logoContainer.AbsolutePosition.Y + logoContainer.AbsoluteSize.Y - stage.AbsolutePosition.Y
		local maxProgressY = math.max(logoBottom + 10, vp.Y - 126)
		local progressY = math.min(math.floor(logoBottom + 24), math.floor(maxProgressY))
		progressContainer.Position = UDim2.new(0.5, 0, 0, progressY)
		queueStatus.Position = UDim2.new(0.5, 0, 0, math.floor(logoBottom + 18))
		local maxTrackWidth = math.max(160, math.min(420, vp.X - 48))
		progressSize.MinSize = Vector2.new(math.min(200, maxTrackWidth), 44)
		progressSize.MaxSize = Vector2.new(maxTrackWidth, 44)
	end
	local queuePlaceConn = logoContainer:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeUnderLogo)
	local logoPosConn = logoContainer:GetPropertyChangedSignal("AbsolutePosition"):Connect(placeUnderLogo)
	local stageResizeConn = stage:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeUnderLogo)
	placeUnderLogo()

	local destroyed = false
	local logoRevealed = false
	local skipConn: RBXScriptConnection? = nil
	local skipAllowed = true
	local queueVisible = false
	local targetProgress = 0
	local displayedProgress = 0
	local lastPercent = 0
	local shimmerClock = 0

	local barAnimConn = RunService.RenderStepped:Connect(function(dt: number)
		if destroyed then
			return
		end
		if displayedProgress < targetProgress then
			local delta = targetProgress - displayedProgress
			local step = delta * math.min(1, dt * BAR_DAMPING_RATE)
			if delta <= 0.003 then
				displayedProgress = targetProgress
			else
				displayedProgress = math.min(targetProgress, displayedProgress + math.max(step, dt * 0.08))
			end
			barFill.Size = UDim2.fromScale(displayedProgress, 1)
			local pct = math.floor(displayedProgress * 100 + 0.5)
			if pct ~= lastPercent then
				lastPercent = pct
				percentLabel.Text = string.format("%d%%", pct)
			end
		end
		if progressContainer.Visible and displayedProgress > 0.01 then
			shimmerClock = (shimmerClock + dt * 1.15) % 1.8
			shimmerGradient.Offset = Vector2.new(-0.9 + shimmerClock, 0)
		end
	end)

	local self = {} :: View
	self.PreloadTargets = { logoImage }

	function self.RevealLogo(_: View)
		if logoRevealed or destroyed then
			return
		end
		logoRevealed = true
		placeUnderLogo()
		local info = TweenInfo.new(LOGO_REVEAL_DURATION, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		TweenService:Create(logoImage, info, { ImageTransparency = 0 }):Play()
		TweenService:Create(logoScale, info, { Scale = 1.0 }):Play()
		TweenService:Create(barTrack, info, { BackgroundTransparency = 0.08 }):Play()
		TweenService:Create(trackStroke, info, { Transparency = 0.40 }):Play()
		TweenService:Create(barFill, info, { BackgroundTransparency = 0 }):Play()
		TweenService:Create(statusLabel, info, { TextTransparency = 0 }):Play()
		TweenService:Create(statusStroke, info, { Transparency = 0 }):Play()
		TweenService:Create(percentLabel, info, { TextTransparency = 0 }):Play()
		TweenService:Create(percentStroke, info, { Transparency = 0 }):Play()
	end

	function self.SetProgress(_: View, alpha: number, statusText: string?)
		if destroyed then
			return
		end
		if alpha == alpha then
			targetProgress = math.max(targetProgress, math.clamp(alpha, 0, 1))
		end
		if statusText and statusLabel.Text ~= statusText then
			statusLabel.Text = statusText
		end
	end

	function self.GetDisplayedProgress(_: View): number
		return displayedProgress
	end

	function self.ShowSkip(_: View, onSkip: () -> ())
		if skip.Visible or destroyed or not skipAllowed then
			return
		end
		skip.Visible = true
		skip.TextTransparency = 1
		skip.BackgroundTransparency = 1
		TweenService:Create(skip, TweenInfo.new(0.35), { TextTransparency = 0, BackgroundTransparency = 0 }):Play()
		if skipConn then
			skipConn:Disconnect()
		end
		skipConn = skip.Activated:Connect(onSkip)
		GuiService.SelectedObject = skip
	end

	-- A queued player must not dismiss the screen before they have a plot.
	function self.SetSkipAllowed(_: View, allowed: boolean)
		skipAllowed = allowed
		if destroyed or allowed then
			return
		end
		if GuiService.SelectedObject == skip then
			GuiService.SelectedObject = nil
		end
		skip.Visible = false
	end

	function self.SetQueueStatus(_: View, visible: boolean, position: number?, total: number?)
		if destroyed then
			return
		end
		queueVisible = visible
		if not visible then
			queueStatus.Visible = false
			progressContainer.Visible = true
			return
		end
		placeUnderLogo()
		local place = math.max(1, position or 1)
		local waiting = math.max(place, total or place)
		queueDetail.Text = string.format("Waiting for a free island  ·  Queue position #%d of %d", place, waiting)
		progressContainer.Visible = false
		queueStatus.Visible = true
	end

	function self.FadeOut(_: View, duration: number?)
		if destroyed then
			return
		end
		if GuiService.SelectedObject == skip then
			GuiService.SelectedObject = nil
		end
		skip.Active = false
		skip.Visible = false

		if not logoRevealed then
			logoRevealed = true
			logoImage.ImageTransparency = 0
			logoScale.Scale = 1.0
			barTrack.BackgroundTransparency = 0.08
			trackStroke.Transparency = 0.40
			barFill.BackgroundTransparency = 0
			statusLabel.TextTransparency = 0
			statusStroke.Transparency = 0
			percentLabel.TextTransparency = 0
			percentStroke.Transparency = 0
		end
		if not queueVisible and targetProgress > displayedProgress then
			displayedProgress = targetProgress
			barFill.Size = UDim2.fromScale(displayedProgress, 1)
			percentLabel.Text = string.format("%d%%", math.floor(displayedProgress * 100 + 0.5))
		end

		local wipeDuration = duration or DEFAULT_WIPE_DURATION
		local theta = math.rad(DIAGONAL_ANGLE_DEG)
		-- Local +X axis points up-right; local +Y axis points down-right along the "\" diagonal seam
		local axisU = Vector2.new(math.cos(theta), math.sin(theta))
		local axisV = Vector2.new(-math.sin(theta), math.cos(theta))

		local elapsed = 0
		local stageHidden = false
		local done = false

		local function step(dt: number)
			elapsed += dt
			local alpha = math.clamp(elapsed / wipeDuration, 0, 1)
			local eased = TweenService:GetValue(alpha, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)

			local vp = getViewportSize(stage)
			local spanU = math.abs(axisU.X) * vp.X + math.abs(axisU.Y) * vp.Y
			local spanV = math.abs(axisV.X) * vp.X + math.abs(axisV.Y) * vp.Y

			local curtainW = spanU * CURTAIN_OVERSCAN
			local curtainH = spanV + CURTAIN_HEIGHT_PAD
			local dStart = (curtainW + spanU) * 0.5 + CURTAIN_EDGE_PAD
			local dEnd = -(curtainW + spanU) * 0.5 - CURTAIN_EDGE_PAD
			local d = dStart + (dEnd - dStart) * eased

			curtain.Size = UDim2.fromOffset(math.ceil(curtainW), math.ceil(curtainH))
			curtain.Position = UDim2.fromOffset(vp.X * 0.5 + axisU.X * d, vp.Y * 0.5 + axisU.Y * d)
			curtain.Visible = true

			-- Once the black curtain covers 100% of the screen, drop the backdrop & logo behind it
			-- so the continuing sweep uncovers the live 3D game world and HUD.
			if not stageHidden and d <= (curtainW - spanU) * 0.5 - 4 then
				stageHidden = true
				backdrop.Visible = false
				logoContainer.Visible = false
				progressContainer.Visible = false
				queueStatus.Visible = false
			end

			if alpha >= 1 then
				done = true
			end
		end

		step(0)
		local conn = RunService.RenderStepped:Connect(step)
		while not done and not destroyed do
			task.wait()
		end
		conn:Disconnect()
	end

	function self.Destroy(_: View)
		if destroyed then
			return
		end
		destroyed = true
		barAnimConn:Disconnect()
		if skipConn then
			skipConn:Disconnect()
		end
		queuePlaceConn:Disconnect()
		logoPosConn:Disconnect()
		stageResizeConn:Disconnect()
		gui:Destroy()
	end

	return self
end

return View
