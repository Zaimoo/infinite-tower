--!strict
-- One modal presentation shared by Synthesis and Equip Artifact. No gameplay rules here.
-- Heroes are grouped into sections (HeroPickerFilter.Group): Your squad (slot order, each card with its
-- slot ribbon), Bench, At facilities. Callers may set entry.Section / entry.SquadSlot; otherwise the
-- drawer reads them from the cached profile.
local TweenService = game:GetService("TweenService")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Grimoire = require(ReplicatedStorage.Shared.Util.GildedGrimoire)
local GrimoireIcons = require(ReplicatedStorage.Shared.Util.GrimoireIcons)
local StatFormulas = require(ReplicatedStorage.Shared.Util.StatFormulas)
local HeroPickerFilter = require(ReplicatedStorage.Shared.Util.HeroPickerFilter)
local Card = require(script.Parent.HeroPickerCard)
local Motion = require(script.Parent.Kit.Motion)
local Drawer = {}
Drawer.__index = Drawer
local nextId = 0
local GOLD = Grimoire.Text.Gold

local function new(kind: string, props: { [string]: any }, parent: Instance): any
	local object = Instance.new(kind)
	for key, value in props do (object :: any)[key] = value end
	object.Parent = parent
	return object
end

function Drawer.new(parent: Instance, z: number, onClose: () -> ())
	nextId += 1
	local self: any = setmetatable({}, Drawer)
	self.ActionName = "HeroSelectionDrawer" .. nextId
	self.Serial = 0
	self.OnClose = onClose
	self.Z = z
	self.Root = new("TextButton", {
		Name = "HeroSelectionDrawer", Text = "", AutoButtonColor = false, Selectable = false,
		Active = true, Modal = true, Visible = false, Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(6, 10, 16), BackgroundTransparency = 0.3,
		BorderSizePixel = 0, ZIndex = z, SelectionGroup = true,
		SelectionBehaviorUp = Enum.SelectionBehavior.Stop, SelectionBehaviorDown = Enum.SelectionBehavior.Stop,
		SelectionBehaviorLeft = Enum.SelectionBehavior.Stop, SelectionBehaviorRight = Enum.SelectionBehavior.Stop,
	}, parent)
	self.Panel = new("Frame", {
		Name = "Panel", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -10),
		Size = UDim2.new(1, -24, 0.88, -10), BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0, Active = true, ZIndex = z + 1,
	}, self.Root)
	new("UICorner", { CornerRadius = UDim.new(0, 10) }, self.Panel)
	new("UIStroke", { Color = GOLD, Thickness = 2 }, self.Panel)
	new("UIGradient", { Color = ColorSequence.new(Color3.fromRGB(22, 32, 48), Color3.fromRGB(11, 16, 24)), Rotation = 90 }, self.Panel)
	for _, x in { 0, 1 } do
		new("Frame", {
			Name = "CornerGem", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(x, 0),
			Size = UDim2.fromOffset(12, 12), Rotation = 45, BackgroundColor3 = GOLD, BorderSizePixel = 0, ZIndex = z + 3,
		}, self.Panel)
	end
	self.Title = new("TextLabel", {
		Name = "Title", Position = UDim2.fromOffset(14, 12), Size = UDim2.new(1, -86, 0, 34),
		BackgroundTransparency = 1, Text = "SELECT HERO", TextSize = 24,
		TextColor3 = Color3.new(1, 1, 1), TextScaled = true, ZIndex = z + 2,
	}, self.Panel)
	new("UITextSizeConstraint", { MinTextSize = 16, MaxTextSize = 28 }, self.Title)
	self.Title:SetAttribute("Grimoire", true)
	Grimoire.StyleText(self.Title, "Title")
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(Color3.new(1, 1, 1), GOLD) }, self.Title)

	self.Subtitle = new("TextLabel", {
		Name = "Subtitle", Position = UDim2.fromOffset(14, 47), Size = UDim2.new(1, -86, 0, 24),
		BackgroundTransparency = 1, Text = "", TextSize = 15,
		TextColor3 = Grimoire.Text.Muted, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = z + 2,
	}, self.Panel)
	self.Subtitle:SetAttribute("Grimoire", true)
	Grimoire.StyleText(self.Subtitle, "Body")

	self.CloseButton = new("TextButton", {
		Name = "Close", Position = UDim2.new(1, -58, 0, 14), Size = UDim2.fromOffset(44, 44),
		Text = "", BackgroundColor3 = Color3.fromRGB(22, 32, 48), BorderSizePixel = 0, ZIndex = z + 3,
	}, self.Panel)
	new("UICorner", { CornerRadius = UDim.new(0, 7) }, self.CloseButton)
	new("UIStroke", { Color = GOLD, Thickness = 1.5 }, self.CloseButton)
	self.CloseButton:SetAttribute("Grimoire", true)
	GrimoireIcons.CloseGlyph(self.CloseButton, 18)
	self.CloseButton.Activated:Connect(function() self:Close() end)

	-- Toolbar: search, sort, role filter and "available only" (HeroPickerFilter). The choices stay
	-- for the session, so reopening the picker keeps them.
	self.Query, self.Sort, self.Role, self.AvailableOnly = "", "RECOMMENDED", "ALL", false
	self.Toolbar = new("Frame", {
		Name = "Toolbar", Position = UDim2.fromOffset(14, 78), Size = UDim2.new(1, -28, 0, 36),
		BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.Y, ZIndex = z + 2,
	}, self.Panel)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal, Wraps = true, Padding = UDim.new(0, 8),
		VerticalAlignment = Enum.VerticalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder,
	}, self.Toolbar)
	local function chip(name: string, order: number, width: number): TextButton
		local button = new("TextButton", {
			Name = name, LayoutOrder = order, Size = UDim2.fromOffset(width, 36), AutoButtonColor = true,
			BackgroundColor3 = Color3.fromRGB(22, 32, 48), BorderSizePixel = 0, Text = "", TextSize = 14,
			TextColor3 = Grimoire.Text.Parchment, ZIndex = z + 3,
		}, self.Toolbar)
		new("UICorner", { CornerRadius = UDim.new(0, 7) }, button)
		new("UIStroke", { Color = GOLD, Thickness = 1, Transparency = 0.35, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, button)
		button:SetAttribute("Grimoire", true)
		Grimoire.StyleText(button, "Body")
		return button
	end
	local searchBox = new("Frame", {
		Name = "SearchBox", LayoutOrder = 1, Size = UDim2.fromOffset(240, 36),
		BackgroundColor3 = Color3.fromRGB(9, 14, 23), BorderSizePixel = 0, ZIndex = z + 3,
	}, self.Toolbar)
	new("UICorner", { CornerRadius = UDim.new(0, 7) }, searchBox)
	new("UIStroke", { Color = GOLD, Thickness = 1, Transparency = 0.35 }, searchBox)
	self.Search = new("TextBox", {
		Name = "Search", Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -24, 1, 0),
		BackgroundTransparency = 1, ClearTextOnFocus = false, Text = "", PlaceholderText = "Search heroes or roles",
		PlaceholderColor3 = Grimoire.Text.Muted, TextColor3 = Grimoire.Text.Parchment, TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = z + 4,
	}, searchBox)
	self.Search:SetAttribute("Grimoire", true)
	Grimoire.StyleText(self.Search, "Body")
	self.Search:GetPropertyChangedSignal("Text"):Connect(function()
		if self.Search.Text == self.Query then return end
		self.Query = self.Search.Text
		self:Rebuild(true)
	end)
	self.SortButton = chip("Sort", 2, 170)
	self.SortButton.Activated:Connect(function()
		self.Sort = HeroPickerFilter.Next(HeroPickerFilter.Sorts :: any, self.Sort)
		self:Rebuild(true)
	end)
	self.RoleButton = chip("Role", 3, 150)
	self.RoleButton.Activated:Connect(function()
		self.Role = HeroPickerFilter.Next(HeroPickerFilter.Roles(self.Entries or {}), self.Role)
		self:Rebuild(true)
	end)
	self.AvailableButton = chip("AvailableOnly", 4, 150)
	self.AvailableButton.Activated:Connect(function()
		self.AvailableOnly = not self.AvailableOnly
		self:Rebuild(true)
	end)
	self.ResetButton = chip("Reset", 5, 80)
	self.ResetButton.Activated:Connect(function()
		self.Query, self.Sort, self.Role, self.AvailableOnly = "", "RECOMMENDED", "ALL", false
		self.Search.Text = ""
		self:Rebuild(true)
	end)

	self.Scroll = new("ScrollingFrame", {
		Name = "Heroes", Position = UDim2.fromOffset(14, 82), Size = UDim2.new(1, -28, 1, -118),
		BackgroundTransparency = 1, BorderSizePixel = 0, CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 6, ScrollBarImageColor3 = GOLD, ZIndex = z + 2,
	}, self.Panel)
	-- One block per section (header + its own grid), stacked.
	new("UIListLayout", { Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }, self.Scroll)
	self.CellSize = UDim2.fromOffset(170, 254)
	self.Grids = {}
	new("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 10), PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 12) }, self.Scroll)
	self.Footer = new("TextLabel", {
		Name = "Footer", Position = UDim2.new(0, 18, 1, -30), Size = UDim2.new(1, -36, 0, 24),
		BackgroundTransparency = 1, Text = "", TextSize = 14,
		TextColor3 = GOLD, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = z + 2,
	}, self.Panel)
	self.Footer:SetAttribute("Grimoire", true)
	Grimoire.StyleText(self.Footer, "Body")

	self.Empty = new("TextLabel", {
		Name = "Empty", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
		Text = "No heroes in your roster.", TextSize = 15,
		TextColor3 = Grimoire.Text.Muted, Visible = false, ZIndex = z + 3,
	}, self.Panel)
	self.Empty.Position = UDim2.fromOffset(14, 82)
	self.Empty.Size = UDim2.new(1, -28, 1, -118)
	self.Empty:SetAttribute("Grimoire", true)
	Grimoire.StyleText(self.Empty, "Body")

	local function resize()
		local compact = self.Root.AbsoluteSize.Y < 700
		self.Panel.Size = UDim2.new(1, -24, if compact then 0.98 else 0.94, -10)
		self.Title.Position = UDim2.fromOffset(14, if compact then 0 else 12)
		self.Subtitle.Position = UDim2.fromOffset(14, if compact then 30 else 47)
		self.Subtitle.TextSize = if compact then 13 else 15
		self.CloseButton.Position = UDim2.new(1, -58, 0, if compact then 4 else 14)
		local toolbarTop = if compact then 52 else 78
		self.Toolbar.Position = UDim2.fromOffset(14, toolbarTop)
		local narrow = self.Panel.AbsoluteSize.X < 640
		self.Search.Parent.Size = UDim2.new(if narrow then 1 else 0, if narrow then 0 else 240, 0, 36)
		local scrollTop = toolbarTop + math.max(36, self.Toolbar.AbsoluteSize.Y) + 8
		self.Scroll.Position = UDim2.fromOffset(14, scrollTop)
		self.Scroll.Size = UDim2.new(1, -28, 1, -(scrollTop + (if compact then 26 else 36)))
		self.Empty.Position = self.Scroll.Position
		self.Empty.Size = self.Scroll.Size
		self.Footer.Position = UDim2.new(0, 18, 1, if compact then -22 else -30)
		self.Footer.Size = UDim2.new(1, -36, 0, if compact then 18 else 24)
		self.Footer.TextSize = if compact then 12 else 14
		local width = math.max(1, self.Scroll.AbsoluteSize.X - 16)
		local wideCards = compact and width >= 420
		self.WideCards = wideCards
		for _, button in self.Buttons or {} do Card.Resize(button, wideCards) end
		local columnPitch = if wideCards then 212 else 166
		local columns = math.max(1, math.floor((width + 12) / columnPitch))
		self.Columns = columns
		self.CellSize = UDim2.fromOffset(math.floor((width - (columns - 1) * 12) / columns), if wideCards then Card.WideHeight else Card.TallHeight)
		for _, grid in self.Grids or {} do grid.CellSize = self.CellSize end
		self:LinkFocus()
	end
	self.Scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
	self.Toolbar:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
	self.Panel:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
	self.Root:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
	local inputConnection = UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
		if self.Opened and UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then
			GuiService.SelectedObject = self.Buttons[1] or self.CloseButton
		end
	end)
	self.Root.Destroying:Connect(function()
		inputConnection:Disconnect()
		self:CancelWork()
		if self.BackContext then self.BackContext:Destroy(); self.BackContext = nil end
	end)
	Grimoire.Watch(self.Root)
	resize()
	return self
end

function Drawer.CancelWork(self: any)
	self.Serial += 1
	if self.Tween then self.Tween:Cancel(); self.Tween = nil end
	if self.Completion then self.Completion:Disconnect(); self.Completion = nil end
	if self.FocusTask then task.cancel(self.FocusTask); self.FocusTask = nil end
end

-- Gamepad navigation across the section grids: left/right walk the list, up/down move a row and keep
-- the column (clamped to a shorter row), so a section header never traps the selection.
function Drawer.LinkFocus(self: any)
	local buttons = self.Buttons or {}
	local columns = self.Columns or 1
	self.CloseButton.NextSelectionDown = buttons[1] or self.SortButton or self.CloseButton
	local rows = {}
	for _, section in self.SectionButtons or { buttons } do
		for start = 1, #section, columns do
			table.insert(rows, table.move(section, start, math.min(start + columns - 1, #section), 1, {}))
		end
	end
	for r, row in rows do
		for c, button in row do
			local up, down = rows[r - 1], rows[r + 1]
			button.NextSelectionUp = if up then up[math.min(c, #up)] else self.CloseButton
			button.NextSelectionDown = if down then down[math.min(c, #down)] else button
		end
	end
	for i, button in buttons do
		button.NextSelectionLeft = buttons[i - 1] or button
		button.NextSelectionRight = buttons[i + 1] or button
	end
end

-- The caller's entries in its preferred order ("Recommended"); the toolbar filters and re-sorts them.
function Drawer.SetContent(self: any, title: string, subtitle: string, entries: { any }, onSelect: (string) -> (), emptyText: string?)
	self.Title.Text, self.Subtitle.Text = title, subtitle
	self.EmptyText = emptyText or "No heroes in your roster."
	self.OnSelect = onSelect
	local profile = (_G :: any).CurrentProfile
	for _, entry in entries do
		local hero = entry.Hero
		if entry.Rarity == nil then entry.Rarity = StatFormulas.GetHeroRarity(hero) end
		if entry.Section == nil then
			local live = profile and profile.Heroes and profile.Heroes[entry.UUID] or hero
			entry.Section, entry.SquadSlot = HeroPickerFilter.Classify(live, profile)
		end
		if entry.Power == nil then
			local ok, power = pcall(function()
				local known = profile and profile.SquadPowerByHero and profile.SquadPowerByHero[hero.UUID]
				return known or StatFormulas.GetHeroPower(hero, StatFormulas.GetEquippedArtifact(profile, hero))
			end)
			entry.Power = if ok and type(power) == "number" then power else 0
		end
	end
	self.Entries = entries
	-- A role that no longer exists in this list falls back to All.
	if not table.find(HeroPickerFilter.Roles(entries), self.Role) then self.Role = "ALL" end
	self:Rebuild(false)
end

function Drawer.RenderToolbar(self: any, shownCount: number, total: number)
	self.SortButton.Text = "Sort: " .. (HeroPickerFilter.SortLabels[self.Sort] or self.Sort)
	self.RoleButton.Text = "Role: " .. (if self.Role == "ALL" then "All" else self.Role)
	self.AvailableButton.Text = if self.AvailableOnly then "Available only" else "All heroes"
	local filtered = self.Query ~= "" or self.Role ~= "ALL" or self.AvailableOnly or self.Sort ~= "RECOMMENDED"
	self.ResetButton.Visible = filtered
	for _, button in { self.RoleButton, self.AvailableButton } do
		local active = (button == self.RoleButton and self.Role ~= "ALL") or (button == self.AvailableButton and self.AvailableOnly)
		button.BackgroundColor3 = if active then Color3.fromRGB(74, 52, 24) else Color3.fromRGB(22, 32, 48)
	end
	self.Footer.Text = if shownCount == total then string.format("%d heroes", total)
		else string.format("%d of %d heroes", shownCount, total)
end

function Drawer.Rebuild(self: any, resetScroll: boolean)
	local all = self.Entries or {}
	local entries = HeroPickerFilter.Apply(all, { Query = self.Query, Sort = self.Sort, Role = self.Role, AvailableOnly = self.AvailableOnly })
	local selected = GuiService.SelectedObject
	local focusUUID = selected and selected:GetAttribute("HeroUUID")
	local hadFocus = selected and selected:IsDescendantOf(self.Scroll)
	for _, child in self.Scroll:GetChildren() do if child:IsA("GuiObject") then child:Destroy() end end
	self.Empty.Text = if #all == 0 then self.EmptyText or "No heroes in your roster." else "No heroes match. Clear the search or filters."
	self.Empty.Visible = #entries == 0
	self:RenderToolbar(#entries, #all)
	self.Buttons, self.SectionButtons, self.Grids = {}, {}, {}
	local focus = nil
	for order, group in HeroPickerFilter.Group(entries) do
		local block = new("Frame", {
			Name = "Section_" .. group.Key, LayoutOrder = order, Size = UDim2.fromScale(1, 0),
			AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, ZIndex = self.Z + 2,
		}, self.Scroll)
		new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, block)
		local header = new("TextLabel", {
			Name = "Header", LayoutOrder = 1, Size = UDim2.new(1, -8, 0, 22), BackgroundTransparency = 1,
			Text = string.format("%s  ·  %d", string.upper(group.Title), #group.Entries), TextSize = 15,
			TextColor3 = if group.Key == "SQUAD" then GOLD else Grimoire.Text.Muted,
			TextXAlignment = Enum.TextXAlignment.Left, ZIndex = self.Z + 3,
		}, block)
		header:SetAttribute("Grimoire", true)
		Grimoire.StyleText(header, "Title")
		local gridHost = new("Frame", {
			Name = "Grid", LayoutOrder = 2, Size = UDim2.fromScale(1, 0), AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1, ZIndex = self.Z + 2,
		}, block)
		table.insert(self.Grids, new("UIGridLayout", {
			CellSize = self.CellSize, CellPadding = UDim2.fromOffset(12, 14),
			HorizontalAlignment = Enum.HorizontalAlignment.Left, SortOrder = Enum.SortOrder.LayoutOrder,
		}, gridHost))
		local sectionButtons = {}
		for i, entry in group.Entries do
			local button = Card.Create(gridHost, entry, i, self.Z + 3, function(uuid)
				if self.Opened and self.Root.Visible and self.OnSelect then self.OnSelect(uuid) end
			end)
			Card.Resize(button, self.WideCards == true)
			table.insert(self.Buttons, button)
			table.insert(sectionButtons, button)
			if entry.UUID == focusUUID or (not focusUUID and entry.Selected) then focus = button end
		end
		table.insert(self.SectionButtons, sectionButtons)
	end
	if resetScroll then self.Scroll.CanvasPosition = Vector2.zero end
	self:LinkFocus()
	if hadFocus then GuiService.SelectedObject = focus or self.Buttons[1] or self.CloseButton end
end

function Drawer.Open(self: any, returnFocus: GuiObject?)
	if self.Opened then return end
	self:CancelWork()
	if not self.Root.Visible then self.ReturnFocus = returnFocus or GuiService.SelectedObject end
	self.Opened = true
	GuiService.SelectedObject = nil
	self.Root.Visible = true
	self.Scroll.CanvasPosition = Vector2.zero
	self.Panel.Position = UDim2.new(0.5, 0, 1.9, 0)
	self.Tween = TweenService:Create(self.Panel, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = UDim2.new(0.5, 0, 1, -10) })
	self.Tween:Play()
	-- Cards pop in one after another (UI overhaul plan §4.8 Stagger; skipped with Reduce Motion).
	local cards = {}
	for _, button in self.Buttons do
		local card = button.Parent
		if card and card:IsA("GuiObject") then table.insert(cards, card) end
	end
	Motion.Stagger(cards)
	if self.BackContext then self.BackContext:Destroy() end
	local context = Instance.new("InputContext")
	context.Name = self.ActionName
	context.Priority = 4000
	context.Sink = true
	local back = Instance.new("InputAction")
	back.Name = "CloseDrawer"
	back.Type = Enum.InputActionType.Bool
	back.Parent = context
	for _, key in { Enum.KeyCode.ButtonB, Enum.KeyCode.Backspace } do
		local binding = Instance.new("InputBinding")
		binding.KeyCode = key
		binding.Parent = back
	end
	-- Backspace while typing (chat, the search box) edits text; it doesn't close the drawer.
	back.Pressed:Connect(function()
		if UserInputService:GetFocusedTextBox() then return end
		self:Close()
	end)
	context.Parent = Players.LocalPlayer:WaitForChild("PlayerScripts")
	self.BackContext = context
	local serial = self.Serial
	self.FocusTask = task.delay(0.24, function()
		self.FocusTask = nil
		if serial == self.Serial and self.Opened and UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then
			GuiService.SelectedObject = self.Buttons[1] or self.CloseButton
		end
	end)
end

function Drawer.Close(self: any, immediate: boolean?)
	if not self.Root.Visible then return end
	self:CancelWork()
	self.Opened = false
	local function finish()
		local selected = GuiService.SelectedObject
		local restore = selected and selected:IsDescendantOf(self.Root)
		self.Root.Visible = false
		if self.BackContext then self.BackContext:Destroy(); self.BackContext = nil end
		self.OnClose() -- re-enable the opener before restoring selection
		if restore then
			local target = self.ReturnFocus
			GuiService.SelectedObject = nil
			local serial = self.Serial
			self.FocusTask = task.defer(function()
				self.FocusTask = nil
				if serial ~= self.Serial or self.Root.Visible or not target or not target.Parent then return end
				local ancestor: Instance? = target
				while ancestor and ancestor:IsA("GuiObject") do
					if not ancestor.Visible then return end
					ancestor = ancestor.Parent
				end
				if target.Visible and target.Selectable and target.Interactable then GuiService.SelectedObject = target end
			end)
		end
		self.ReturnFocus = nil
	end
	if immediate then finish(); return end
	self.Tween = TweenService:Create(self.Panel, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Position = UDim2.new(0.5, 0, 1.9, 0) })
	self.Completion = self.Tween.Completed:Once(function(state)
		if state == Enum.PlaybackState.Completed then finish() end
	end)
	self.Tween:Play()
end

return Drawer
