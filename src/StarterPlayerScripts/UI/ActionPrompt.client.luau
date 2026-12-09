--!strict
-- StarterPlayerScripts/UI/ActionPrompt.client.luau
-- The game's own action prompt in place of Roblox's default ProximityPrompt look. Every prompt is
-- switched to Style = Custom on this client (servers keep creating plain prompts), and
-- ProximityPromptService's PromptShown/PromptHidden draw a Brighter Grimoire card instead: key cap,
-- action and object text, a gold hold bar for HoldDuration prompts, and a tap/click target when
-- the prompt is ClickablePrompt. Triggering still goes through the prompt itself, so every
-- PromptTriggered listener (TowerController, MasterController, ...) works unchanged.
-- Placement: the card is drawn on top of the world (AlwaysOnTop) and, every frame it is shown,
-- pulled toward the player onto the near edge of its facility's footprint (Util/PromptPlacement),
-- so prompts anchored inside a model (the fountain, the portals) read in front of it instead of
-- being hidden by it. A prompt's numeric "PromptReach" attribute overrides the footprint reach.
-- A prompt with PromptHang = "Below" draws its card under the anchor, clear of a label overhead.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local UI = script.Parent
local Kit = require(UI:WaitForChild("Kit"))
local UIFeel = require(UI:WaitForChild("UIFeel"))
local Tokens = Kit.Tokens
local New = Tokens.New
local PromptPlacement = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"):WaitForChild("PromptPlacement"))

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local GAMEPAD_LABELS: { [Enum.KeyCode]: string } = {
	[Enum.KeyCode.ButtonA] = "A", [Enum.KeyCode.ButtonB] = "B", [Enum.KeyCode.ButtonX] = "X", [Enum.KeyCode.ButtonY] = "Y",
	[Enum.KeyCode.ButtonL1] = "LB", [Enum.KeyCode.ButtonR1] = "RB", [Enum.KeyCode.ButtonL2] = "LT", [Enum.KeyCode.ButtonR2] = "RT",
	[Enum.KeyCode.DPadUp] = "Up", [Enum.KeyCode.DPadDown] = "Down", [Enum.KeyCode.DPadLeft] = "Left", [Enum.KeyCode.DPadRight] = "Right",
}

local function adopt(instance: Instance)
	if instance:IsA("ProximityPrompt") then instance.Style = Enum.ProximityPromptStyle.Custom end
end
for _, d in workspace:GetDescendants() do adopt(d) end
workspace.DescendantAdded:Connect(adopt)

-- BillboardGuis render only as direct LayerCollectors under PlayerGui (or a Folder), never inside a ScreenGui.
local gui = New("Folder", { Name = "ActionPrompts" }, playerGui)

local function keyLabel(prompt: ProximityPrompt, inputType: Enum.ProximityPromptInputType): string
	if inputType == Enum.ProximityPromptInputType.Touch then return "TAP" end
	if inputType == Enum.ProximityPromptInputType.Gamepad then
		return GAMEPAD_LABELS[prompt.GamepadKeyCode] or prompt.GamepadKeyCode.Name
	end
	local code = prompt.KeyboardKeyCode
	local text = UserInputService:GetStringForKeyCode(code)
	if text == nil or text == "" then text = code.Name end
	return string.upper(text)
end

type View = {
	Billboard: BillboardGui,
	Cleanup: { RBXScriptConnection },
	ReleaseHold: (() -> ())?,
	Anchor: Instance,
	Box: CFrame?, -- the facility footprint (nearest Model's bounding box), captured on show
	BoxHalf: Vector3?,
	ReachOverride: number?,
}
local views: { [ProximityPrompt]: View } = {}

local function anchorPosition(anchor: Instance): Vector3?
	if anchor:IsA("Attachment") then
		return anchor.WorldPosition
	elseif anchor:IsA("BasePart") then
		return anchor.Position
	end
	return nil
end

local function viewerPosition(): Vector3?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root.Position
	end
	local camera = workspace.CurrentCamera
	return camera and camera.CFrame.Position
end

-- Slides the card toward the player, out of the facility it belongs to (see PromptPlacement).
local function place(view: View)
	local at, viewer = anchorPosition(view.Anchor), viewerPosition()
	if not at or not viewer then
		return
	end
	local reach = view.ReachOverride
	if reach == nil then
		local box, half = view.Box, view.BoxHalf
		if box and half then
			local p = box:PointToObjectSpace(at)
			local d = box:VectorToObjectSpace(Vector3.new(viewer.X - at.X, 0, viewer.Z - at.Z))
			reach = PromptPlacement.Reach(PromptPlacement.ExitDistance(p.X, p.Z, d.X, d.Z, half.X, half.Z))
		else
			reach = 0
		end
	end
	local dx, dz = PromptPlacement.Offset(at.X, at.Z, viewer.X, viewer.Z, reach :: number)
	view.Billboard.StudsOffsetWorldSpace = Vector3.new(dx, 0, dz)
end

local function hide(prompt: ProximityPrompt)
	local view = views[prompt]
	if not view then return end
	views[prompt] = nil
	if view.ReleaseHold then
		view.ReleaseHold()
	end
	for _, c in view.Cleanup do c:Disconnect() end
	local card = view.Billboard:FindFirstChild("Card") :: GuiObject?
	local scale = card and card:FindFirstChildOfClass("UIScale")
	if scale and not UIFeel.ReducedMotion() then
		local t = TweenService:Create(scale, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 0.6 })
		t.Completed:Once(function() view.Billboard:Destroy() end)
		t:Play()
	else
		view.Billboard:Destroy()
	end
end

local function show(prompt: ProximityPrompt, inputType: Enum.ProximityPromptInputType)
	hide(prompt)
	local parent = prompt.Parent
	local adornee: Instance? = nil
	if parent and (parent:IsA("BasePart") or parent:IsA("Attachment")) then
		adornee = parent
	elseif parent and parent:IsA("Model") then
		adornee = parent.PrimaryPart or parent:FindFirstChildWhichIsA("BasePart", true)
	else
		adornee = prompt:FindFirstAncestorWhichIsA("BasePart")
	end
	if not adornee then return end

	local touch = inputType == Enum.ProximityPromptInputType.Touch
	-- PromptHang = "Below": the card hangs under its anchor instead of rising above it, for prompts
	-- whose object already has its own label overhead (the Open Forge pedestals).
	local hangBelow = prompt:GetAttribute("PromptHang") == "Below"
	local billboard = New("BillboardGui", {
		Name = "Prompt_" .. prompt.Name, Adornee = adornee, AlwaysOnTop = true, Active = true,
		Size = UDim2.fromOffset(360, 82), SizeOffset = Vector2.new(0, if hangBelow then -0.5 else 0.5),
		StudsOffset = Vector3.new(0, if hangBelow then -0.3 else 1.8, 0), LightInfluence = 0, MaxDistance = prompt.MaxActivationDistance + 30,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling, ResetOnSpawn = false,
	}, gui)

	-- The card: a TextButton so touch and mouse can press it when the prompt is clickable.
	local card: TextButton = New("TextButton", {
		Name = "Card", Text = "", AutoButtonColor = false, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(0, 64), AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = Color3.fromRGB(20, 28, 44), BackgroundTransparency = 0.08, BorderSizePixel = 0,
		Active = prompt.ClickablePrompt, Selectable = false,
	}, billboard)
	New("UICorner", { CornerRadius = UDim.new(0, 14) }, card)
	New("UIStroke", { Color = Color3.fromRGB(82, 188, 255), Thickness = 2.6, LineJoinMode = Enum.LineJoinMode.Round, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, card)
	local scale = New("UIScale", { Scale = if UIFeel.ReducedMotion() then 1 else 0.6 }, card)

	local content = New("Frame", {
		Name = "Content", BackgroundTransparency = 1, Size = UDim2.fromOffset(0, 64), AutomaticSize = Enum.AutomaticSize.X, ZIndex = 2,
	}, card)
	New("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 18) }, content)
	New("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, 12), SortOrder = Enum.SortOrder.LayoutOrder,
	}, content)

	-- Key cap with the hold ring drawn as a filling gold bar beneath it.
	local cap = New("Frame", { Name = "KeyCap", LayoutOrder = 1, Size = UDim2.fromOffset(if touch then 56 else 44, 44), ZIndex = 3 }, content)
	Tokens.Paint(cap, Tokens.Intent.Primary, Tokens.Radius.Tile, 2, 0.1)
	Tokens.Label(cap, keyLabel(prompt, inputType), if touch then 16 else 22, "Title", {
		Name = "Key", Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = Tokens.Ink, TextStrokeTransparency = 1, ZIndex = 4,
	})

	local texts = New("Frame", {
		Name = "Texts", LayoutOrder = 2, BackgroundTransparency = 1, Size = UDim2.fromOffset(0, 50), AutomaticSize = Enum.AutomaticSize.X, ZIndex = 3,
	}, content)
	New("UIListLayout", { VerticalAlignment = Enum.VerticalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder }, texts)
	local objectLabel = Tokens.Label(texts, prompt.ObjectText, 15, "Body", {
		Name = "Object", LayoutOrder = 1, Size = UDim2.fromOffset(0, 20), AutomaticSize = Enum.AutomaticSize.X,
		TextColor3 = Color3.fromRGB(196, 214, 236), Visible = prompt.ObjectText ~= "", ZIndex = 4,
	})
	local actionLabel = Tokens.Label(texts, prompt.ActionText, 21, "Title", {
		Name = "Action", LayoutOrder = 2, Size = UDim2.fromOffset(0, 28), AutomaticSize = Enum.AutomaticSize.X,
		TextColor3 = Tokens.Text.White, ZIndex = 4,
	})
	for _, l in { objectLabel, actionLabel } do New("UISizeConstraint", { MaxSize = Vector2.new(250, 44) }, l) end

	-- Hold progress along the card's bottom edge (HoldDuration > 0 only).
	local track = New("Frame", {
		Name = "HoldTrack", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -5),
		Size = UDim2.new(1, -20, 0, 4), BackgroundColor3 = Tokens.Ink, BackgroundTransparency = 0.4,
		BorderSizePixel = 0, Visible = prompt.HoldDuration > 0, ZIndex = 5,
	}, card)
	New("UICorner", { CornerRadius = UDim.new(1, 0) }, track)
	local fill = New("Frame", {
		Name = "Fill", Size = UDim2.fromScale(0, 1), BackgroundColor3 = Tokens.Severity.reward, BorderSizePixel = 0, ZIndex = 6,
	}, track)
	New("UICorner", { CornerRadius = UDim.new(1, 0) }, fill)
	local holdTween: Tween? = nil
	local function resetHold()
		if holdTween then holdTween:Cancel(); holdTween = nil end
		fill.Size = UDim2.fromScale(0, 1)
	end

	local cleanup: { RBXScriptConnection } = {}
	table.insert(cleanup, prompt.PromptButtonHoldBegan:Connect(function(who: Player)
		if who ~= player or prompt.HoldDuration <= 0 then return end
		resetHold()
		holdTween = TweenService:Create(fill, TweenInfo.new(prompt.HoldDuration, Enum.EasingStyle.Linear), { Size = UDim2.fromScale(1, 1) })
		;(holdTween :: Tween):Play()
	end))
	table.insert(cleanup, prompt.PromptButtonHoldEnded:Connect(function(who: Player)
		if who == player then resetHold() end
	end))
	table.insert(cleanup, prompt.Triggered:Connect(function(who: Player)
		if who ~= player then return end
		resetHold()
		UIFeel.Pop(card, 0.1)
	end))
	for _, prop in { "ActionText", "ObjectText" } do
		table.insert(cleanup, prompt:GetPropertyChangedSignal(prop):Connect(function()
			actionLabel.Text = prompt.ActionText
			objectLabel.Text = prompt.ObjectText
			objectLabel.Visible = prompt.ObjectText ~= ""
		end))
	end

	-- Touch and mouse press the card itself (ClickablePrompt), like the default prompt.
	local releaseHold: (() -> ())? = nil
	if prompt.ClickablePrompt then
		local pressed = false
		releaseHold = function()
			if not pressed then return end
			pressed = false
			prompt:InputHoldEnd()
		end
		table.insert(cleanup, card.InputBegan:Connect(function(input: InputObject)
			if pressed then return end
			if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
				pressed = true
				prompt:InputHoldBegin()
			end
		end))
		table.insert(cleanup, card.InputEnded:Connect(function(input: InputObject)
			if not pressed then return end
			if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
				if releaseHold then releaseHold() end
			end
		end))
	end

	-- The facility's footprint: the nearest Model around the anchor (static, so measured once).
	local box: CFrame?, boxHalf: Vector3? = nil, nil
	local owner = (adornee :: Instance):FindFirstAncestorWhichIsA("Model")
	if owner then
		local ok, cf, size = pcall(owner.GetBoundingBox, owner)
		if ok then
			box, boxHalf = cf, size / 2
		end
	end
	local override = prompt:GetAttribute("PromptReach")
	local view: View = {
		Billboard = billboard, Cleanup = cleanup, ReleaseHold = releaseHold, Anchor = adornee :: Instance,
		Box = box, BoxHalf = boxHalf, ReachOverride = if type(override) == "number" then math.max(0, override) else nil,
	}
	views[prompt] = view
	place(view)
	if not UIFeel.ReducedMotion() then
		TweenService:Create(scale, TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end
end

RunService.Heartbeat:Connect(function()
	for _, view in views do
		place(view)
	end
end)

ProximityPromptService.PromptShown:Connect(function(prompt: ProximityPrompt, inputType: Enum.ProximityPromptInputType)
	if prompt.Style ~= Enum.ProximityPromptStyle.Custom then return end
	show(prompt, inputType)
end)
ProximityPromptService.PromptHidden:Connect(hide)
