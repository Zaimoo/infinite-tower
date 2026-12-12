--!strict
-- StarterPlayerScripts/UI/Hud/HeroIndex.luau
-- Master Compendium (Phase 5 §4.7), drawn in Gilded Grimoire:
--   * Mode Switcher: [HEROES] and [ARTIFACTS] compendiums
--   * HERO INDEX:
--       - Left: banners with collection bar (owned / total).
--       - Middle: hero cards with owned counts; ALL / OWNED / MISSING.
--       - Right: selected hero portrait, rarity badge, archetype, stats, kit, drop rate, summon button.
--   * ARTIFACT INDEX:
--       - Left: artifact categories (All, 6 Archetypes, Echoes of the Rift banner) with collection bars.
--       - Middle: artifact cards with 3D models/previews, star rating, rarity tint, owned counts.
--       - Right: 3D preview, stats (Power, Dmg Multiplier, AtkSpd), description, wielders, forge recipe, and Blacksmith button.
--   * RELIC INDEX (GDD §5.5.1):
--       - Left: the ten biomes with collection bars (relics banked at least once / 4).
--       - Middle: the biome's Geode, Urn, Core and Heart (silhouettes until banked), with banked counts.
--       - Right: 3D model, tier, biome floors, description, who drops it, payout range, hauling rules, times banked.
-- Client-only: catalog data plus the synced profile. Narrow screens show one column at a time with
-- a back button. ButtonB / the close button closes it.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")

local React = require(ReplicatedStorage:WaitForChild("Packages"):WaitForChild("React"))
local Shared = ReplicatedStorage:WaitForChild("Shared")
local HeroCatalog = require(Shared:WaitForChild("Config"):WaitForChild("HeroCatalog"))
local ArtifactCatalog = require(Shared:WaitForChild("Config"):WaitForChild("ArtifactCatalog"))
local Skills = require(Shared:WaitForChild("Config"):WaitForChild("ArchetypeCombatSkills"))
local StatBalance = require(Shared:WaitForChild("Config"):WaitForChild("StatBalance"))
local StatFormulas = require(Shared:WaitForChild("Util"):WaitForChild("StatFormulas"))
local SummonLuck = require(Shared:WaitForChild("Util"):WaitForChild("SummonLuck"))
local RollLuck = require(Shared:WaitForChild("Util"):WaitForChild("RollLuck"))
local HeroBannerOdds = require(Shared:WaitForChild("Util"):WaitForChild("HeroBannerOdds"))
local BannerFairness = require(Shared:WaitForChild("Util"):WaitForChild("BannerFairness"))
local DiscoveryRules = require(Shared:WaitForChild("Util"):WaitForChild("DiscoveryRules"))
local Grimoire = require(Shared:WaitForChild("Util"):WaitForChild("GildedGrimoire"))
local TowerActionLock = require(Shared:WaitForChild("Util"):WaitForChild("TowerActionLock"))
local HubPresence = require(script.Parent.Parent.Parent:WaitForChild("Rendering"):WaitForChild("HubPresence"))
local Portrait = require(script.Parent:WaitForChild("Portrait"))
local Theme = require(script.Parent:WaitForChild("Theme"))
local Components = require(script.Parent:WaitForChild("Components"))
local WindowScale = require(script.Parent.Parent:WaitForChild("WindowScale"))
local ArtifactPreview = require(script.Parent.Parent:WaitForChild("ArtifactPreview"))
local RelicIndexRules = require(Shared:WaitForChild("Util"):WaitForChild("RelicIndexRules"))
local RelicModelBuilder = require(ReplicatedStorage:WaitForChild("Assets"):WaitForChild("RelicModelBuilder"))

local e = React.createElement
local Panel = Components.Panel
local Heavy = Components.HeavyLabel
local Body = Components.Body
local IconAt = Components.IconAt
local Tones = Grimoire.Tones
local TEXT = Grimoire.Text
local INK = Grimoire.Ink

local BANNERS = {
	{ Key = "PERMANENT", Banner = HeroCatalog.PermanentBanner, Tag = "PERMANENT", Tone = "Violet", Summon = "CALL_OF_THE_RIFT" },
	{ Key = "LIMITED", Banner = HeroCatalog.LimitedBanner, Tag = "LIMITED EVENT", Tone = "Bronze", Summon = "A_STARS_ARRIVAL" },
	-- Robux only: its heroes are summoned from the Store, and have no stats of their own (docs/gilded-mirror-plan.md).
	{ Key = "MIRROR", Banner = HeroCatalog.MirrorBanner, Tag = "PREMIUM · STORE", Tone = "Crimson", Summon = "GILDED_MIRROR", Mirror = true },
}

local ARTIFACT_CATEGORIES = {
	{
		Key = "ALL",
		Title = "ALL ARTIFACTS",
		Tag = "MASTER CATALOG · 84 ARTIFACTS",
		Tone = "Gold",
		Icon = "Index",
		FilterFn = function(_seed: any) return true end,
	},
	{
		Key = "SWORD_SHIELD",
		Title = "SWORDS & SHIELDS",
		Tag = "VANGUARD · 14 ARTIFACTS",
		Tone = "Violet",
		Icon = "Vanguard",
		FilterFn = function(seed: any) return seed.Type == "SWORD_SHIELD" end,
	},
	{
		Key = "DAGGERS",
		Title = "DUAL DAGGERS",
		Tag = "STRIKER · 14 ARTIFACTS",
		Tone = "Crimson",
		Icon = "Striker",
		FilterFn = function(seed: any) return seed.Type == "DAGGERS" end,
	},
	{
		Key = "AXE",
		Title = "GREATAXES",
		Tag = "BERSERKER · 14 ARTIFACTS",
		Tone = "Bronze",
		Icon = "Berserker",
		FilterFn = function(seed: any) return seed.Type == "AXE" end,
	},
	{
		Key = "BOW",
		Title = "MARKSMAN BOWS",
		Tag = "MARKSMAN · 14 ARTIFACTS",
		Tone = "Cyan",
		Icon = "Marksman",
		FilterFn = function(seed: any) return seed.Type == "BOW" end,
	},
	{
		Key = "STAFF",
		Title = "SCHOLAR STAVES",
		Tag = "SCHOLAR · 14 ARTIFACTS",
		Tone = "Violet",
		Icon = "Scholar",
		FilterFn = function(seed: any) return seed.Type == "STAFF" end,
	},
	{
		Key = "TOME",
		Title = "HEALER TOMES",
		Tag = "HEALER · 14 ARTIFACTS",
		Tone = "Green",
		Icon = "Healer",
		FilterFn = function(seed: any) return seed.Type == "TOME" end,
	},
	{
		Key = "BANNER",
		Title = "OPEN FORGE",
		Tag = "OPEN FORGE · 84 ARTIFACTS",
		Tone = "Violet",
		Icon = "Forge",
		FilterFn = function(_seed: any) return true end,
	},
}

local WIELDERS_BY_TYPE = {
	SWORD_SHIELD = "Aaron (Uncommon), Morrigan (Superior), Ignis (Legendary)",
	DAGGERS = "Han (Mythical), Velkist (Uncommon), Sovereign Archon (Legendary)",
	AXE = "Gide (Common), Catio (Rare), Rhyman (Exalted)",
	BOW = "Jenna (Common), Astrea (Mythical)",
	STAFF = "Shurn (Common), Eolka (Rare), Solaris (Exalted)",
	TOME = "Valeria (Legendary), Diran (Legendary)",
}

local ARTIFACT_BADGE: { [string]: string } = {
	BOW = "BOW",
	SWORD_SHIELD = "SWD",
	DAGGERS = "DAG",
	AXE = "AXE",
	STAFF = "STF",
	TOME = "TOM",
}

type Filter = "All" | "Owned" | "Missing"
type Mode = "HEROES" | "ARTIFACTS" | "RELICS"

-- Relic tiers, as tones and short labels for the cards (Geode, Urn, Core, Heart).
local RELIC_TIER_TONES = { "Cyan", "Bronze", "Violet", "Crimson" }
local RELIC_TIER_TAGS = { "TIER I · GEODE", "TIER II · URN", "TIER III · CORE", "TIER IV · HEART" }

local CLOSE_ACTION = "HeroIndexClose"

-- Every hero a banner can drop, rarest first, each once (the same list the summon odds window shows).
local function heroesOf(banner: any): { string }
	return HeroBannerOdds.Heroes(banner)
end

-- Owned copies, best star and highest level per template.
local function heroOwnership(profile: any): { [string]: { Copies: number, BestStar: number, BestLevel: number } }
	local owned = {}
	for _, hero in pairs(profile and profile.Heroes or {}) do
		local entry = owned[hero.TemplateId] or { Copies = 0, BestStar = 0, BestLevel = 0 }
		entry.Copies += 1
		entry.BestStar = math.max(entry.BestStar, hero.Stars or 1)
		entry.BestLevel = math.max(entry.BestLevel, hero.Level or 1)
		owned[hero.TemplateId] = entry
	end
	return owned
end

-- Owned copies, best star and highest rarity per artifact template.
local function artifactOwnership(profile: any): { [string]: { Copies: number, BestStar: number, BestRarity: number } }
	local owned = {}
	for _, art in pairs(profile and profile.Artifacts or {}) do
		if art and art.TemplateId then
			local entry = owned[art.TemplateId] or { Copies = 0, BestStar = 0, BestRarity = 0 }
			entry.Copies += 1
			entry.BestStar = math.max(entry.BestStar, art.Star or 1)
			entry.BestRarity = math.max(entry.BestRarity, art.Rarity or 1)
			owned[art.TemplateId] = entry
		end
	end
	return owned
end

local function artifactsOfCategory(cat: any): { string }
	local list = {}
	local order = ArtifactCatalog.CatalogOrder
	for _, id in ipairs(order) do
		local seed = ArtifactCatalog.Seeds[id]
		if seed and cat.FilterFn(seed) then
			table.insert(list, id)
		end
	end
	return list
end

-- Where an artifact comes from in the Open Forge: its Relic-floor scaled pedestal Gold price,
-- exact per-pedestal roll chance (with uncapped Forge Roll Luck), and 1-star sell value.
local function acquisitionText(seed: any, rollLuck: number): string
	local rates = RollLuck.ApplyLuck(ArtifactCatalog.RollRates, rollLuck)
	local chance = (rates[seed.RarityTier] or 0) / #ArtifactCatalog.ArchetypeOrder * (if seed.IsHighStat then 0.4 else 0.6) * 100
	local pct = if chance >= 0.1 then string.format("%.2f", chance) else string.format("%.3f", chance)
	local cost = ArtifactCatalog.GetPedestalCost(seed)
	local floorAnchor = ArtifactCatalog.RarityTargetFloor[seed.RarityTier] or 1
	return string.format("Open Forge pedestal · %s Gold (Floor %d relic scale · free rerolls)\n%s%% chance per pedestal%s · sells for %s Gold at 1★",
		StatBalance.Format(cost), floorAnchor, pct,
		if rollLuck > 0 then string.format(" (+%d%% Roll Luck)", math.round(rollLuck * 100)) else "",
		StatBalance.Format(ArtifactCatalog.CalculateSellPrice(seed.RarityTier, 1)))
end

-- A themed button with its label as a child (a fill gradient would tint text on the button).
local function button(props: { [string]: any }, tone: string, label: string, size: number?)
	local t = Tones[tone] or Tones.Slate
	local inst: { [string]: any } = { Class = "TextButton", Text = "", AutoButtonColor = false, Selectable = true, Radius = 10, Top = t.Top, Bottom = t.Bottom, Rail = t.Rail }
	for k, v in props do inst[k] = v end
	return Panel(inst, {
		Label = Heavy({ Position = UDim2.fromOffset(4, 2), Size = UDim2.new(1, -8, 1, -4), MaxSize = size or 14, Outline = 2, Gold = false, Text = label, ZIndex = (props.ZIndex or 1) + 2 }),
	})
end

-- True while the local Master is on a tower floor (TowerFloorId > 0); follows the attribute and respawns.
-- Summons and the Forge are hub-only (TowerActionLock); the server refuses them anyway.
local function useInTower(): boolean
	local inTower, setInTower = React.useState(HubPresence.InTower())
	React.useEffect(function()
		local attrConn: RBXScriptConnection? = nil
		local function watch(character: Model?)
			if attrConn then attrConn:Disconnect(); attrConn = nil end
			setInTower(HubPresence.InTower())
			if character then
				attrConn = character:GetAttributeChangedSignal("TowerFloorId"):Connect(function()
					setInTower(HubPresence.InTower())
				end)
			end
		end
		watch(Players.LocalPlayer.Character)
		local charConn = Players.LocalPlayer.CharacterAdded:Connect(watch)
		return function()
			charConn:Disconnect()
			if attrConn then attrConn:Disconnect() end
		end
	end, {})
	return inTower
end

-- Pill progress bar (ink track, shaded fill). `label` is drawn inside the bar, over the fill.
local function bar(props: { [string]: any }, fraction: number, color: Color3, label: string?)
	local inst: { [string]: any } = { BackgroundColor3 = Color3.fromRGB(9, 14, 23), BorderSizePixel = 0 }
	for k, v in props do inst[k] = v end
	return e("Frame", inst, {
		Corner = e("UICorner", { CornerRadius = UDim.new(1, 0) }),
		Ink = e("UIStroke", { Color = INK, Thickness = 1.8, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
		Fill = if fraction > 0 then e("Frame", { Size = UDim2.fromScale(math.clamp(fraction, 0.06, 1), 1), BackgroundColor3 = color, BorderSizePixel = 0, ZIndex = (props.ZIndex or 1) + 1 }, {
			Corner = e("UICorner", { CornerRadius = UDim.new(1, 0) }),
			Shade = e("UIGradient", { Rotation = 90, Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(148, 163, 184)) }),
		}) else nil,
		Label = if label then e("TextLabel", {
			Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, FontFace = Grimoire.Fonts.Number, Text = label, TextSize = 13,
			TextColor3 = Color3.new(1, 1, 1), TextStrokeColor3 = INK, TextStrokeTransparency = 0, ZIndex = (props.ZIndex or 1) + 2,
		}) else nil,
	})
end

-- A scrolling list whose bottom edge fades out while more content sits below, so a long detail
-- panel reads as "scroll for more" rather than cut off.
local function FadeScroller(props: { Frame: { [string]: any }, Children: { [string]: any } })
	local more, setMore = React.useState(false)
	local ref = React.useRef(nil)
	React.useEffect(function()
		local sf = ref.current
		if not sf then return nil end
		local function update()
			local hidden = sf.AbsoluteCanvasSize.Y - sf.AbsoluteWindowSize.Y - sf.CanvasPosition.Y
			setMore(hidden > 4)
		end
		update()
		local conns = {
			sf:GetPropertyChangedSignal("CanvasPosition"):Connect(update),
			sf:GetPropertyChangedSignal("AbsoluteCanvasSize"):Connect(update),
			sf:GetPropertyChangedSignal("AbsoluteWindowSize"):Connect(update),
		}
		return function() for _, c in conns do c:Disconnect() end end
	end, {})
	local frame = table.clone(props.Frame)
	frame.ref = ref
	return e(React.Fragment, nil, {
		List = e("ScrollingFrame", frame, props.Children),
		Fade = if more then e("Frame", {
			Name = "MoreBelowFade",
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 6, 1, -6),
			Size = UDim2.new(1, -20, 0, 34),
			BackgroundColor3 = Tones.Deep.Bottom,
			BorderSizePixel = 0,
			ZIndex = (frame.ZIndex or 3) + 5,
		}, {
			Gradient = e("UIGradient", { Rotation = 90, Transparency = NumberSequence.new(1, 0) }),
		}) else nil,
	})
end

-- A titled Deep panel whose content sits in an inner frame (so the rail is not laid out with it).
local function column(order: number, width: UDim, title: string, extra: { [string]: any }?, content: any)
	local kids: { [string]: any } = {
		Heading = Heavy({ Position = UDim2.fromOffset(16, 10), Size = UDim2.new(1, -150, 0, 22), MaxSize = 17, Outline = 2,
			TextXAlignment = Enum.TextXAlignment.Left, Text = title, ZIndex = 3 }),
		Content = content,
	}
	for k, v in extra or {} do kids[k] = v end
	return Panel({ LayoutOrder = order, Size = UDim2.new(width, UDim.new(1, 0)), Top = Tones.Deep.Top, Bottom = Tones.Deep.Bottom, Rail = Tones.Deep.Rail }, kids)
end

local function scroller(children: { [string]: any }, layout: any)
	children.Layout = layout
	children.Padding = e("UIPadding", { PaddingTop = UDim.new(0, 6), PaddingBottom = UDim.new(0, 24), PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 12) })
	return e(FadeScroller, {
		Frame = {
			Position = UDim2.fromOffset(6, 40), Size = UDim2.new(1, -12, 1, -46), BackgroundTransparency = 1, BorderSizePixel = 0,
			ScrollBarThickness = 8, ScrollBarImageColor3 = Color3.fromRGB(240, 196, 110),
			AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), ZIndex = 3,
		},
		Children = children,
	})
end

-- A stat tile: caption over a big inked number.
local function statTile(order: number, caption: string, value: string, color: Color3?)
	return Panel({ LayoutOrder = order, Size = UDim2.new(1 / 3, -6, 1, 0), Radius = 10, Top = Tones.Violet.Top, Bottom = Tones.Violet.Bottom, Rail = Tones.Violet.Rail }, {
		Caption = Body({ Position = UDim2.fromOffset(4, 6), Size = UDim2.new(1, -8, 0, 14), TextSize = 11, TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = TEXT.Muted, Text = caption, ZIndex = 3 }),
		Value = e("TextLabel", { Position = UDim2.fromOffset(4, 22), Size = UDim2.new(1, -8, 0, 24), BackgroundTransparency = 1, FontFace = Grimoire.Fonts.Number,
			TextScaled = true, TextColor3 = color or Color3.new(1, 1, 1), Text = value, ZIndex = 3 }, {
			Limit = e("UITextSizeConstraint", { MaxTextSize = 20 }),
			Ink = e("UIStroke", { Color = INK, Thickness = 2 }),
		}),
	})
end

-- A kit / info section: small gold heading and wrapped body text.
local function section(order: number, title: string, body: string, height: number)
	return e("Frame", { LayoutOrder = order, Size = UDim2.new(1, 0, 0, height), BackgroundTransparency = 1 }, {
		Title = Heavy({ Size = UDim2.new(1, 0, 0, 18), MaxSize = 14, Outline = 1.8, TextXAlignment = Enum.TextXAlignment.Left, Text = title, ZIndex = 3 }),
		Text = Body({ Position = UDim2.fromOffset(0, 20), Size = UDim2.new(1, 0, 1, -20), TextSize = 13, TextWrapped = true, TextTruncate = Enum.TextTruncate.None,
			TextYAlignment = Enum.TextYAlignment.Top, Text = body, ZIndex = 3 }),
	})
end

-- 3D ViewportFrame / Model Preview for Artifacts with emoji fallback.
local function ArtifactPreviewBox(props: { TemplateId: string, Archetype: string, Size: UDim2, ZIndex: number })
	local frameRef = React.useRef(nil :: GuiObject?)
	local hasModel, setHasModel = React.useState(false)

	React.useEffect(function()
		if frameRef.current then
			local ok = ArtifactPreview.Show(frameRef.current, props.TemplateId)
			setHasModel(ok == true)
		end
		return function()
			local preview = frameRef.current and frameRef.current:FindFirstChild("ArtifactModelPreview")
			if preview then preview:Destroy() end
		end
	end, { props.TemplateId })

	return e("Frame", {
		ref = frameRef,
		Size = props.Size,
		BackgroundColor3 = Color3.fromRGB(9, 14, 23),
		BackgroundTransparency = 0,
		ClipsDescendants = true,
		ZIndex = props.ZIndex,
	}, {
		Corner = e("UICorner", { CornerRadius = UDim.new(0, 10) }),
		FallbackBadge = if not hasModel then e("TextLabel", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(56, 36),
			BackgroundTransparency = 1,
			FontFace = Components.LabelFont,
			Text = ARTIFACT_BADGE[props.Archetype] or "WPN",
			TextColor3 = Color3.fromRGB(229, 196, 112),
			TextSize = 18,
			ZIndex = props.ZIndex + 1,
		}) else nil,
	})
end

-- 3D relic model (RelicModelBuilder) in a ViewportFrame. An undiscovered relic is a dark silhouette.
local function RelicPreviewBox(props: { RelicId: string, Found: boolean, Size: UDim2, ZIndex: number })
	local viewportRef = React.useRef(nil :: ViewportFrame?)
	React.useEffect(function()
		local viewport = viewportRef.current
		if not viewport then return nil end
		local ok, model = pcall(RelicModelBuilder.Build, props.RelicId)
		if not ok or not model then return nil end
		for _, object in model:GetDescendants() do
			if object:IsA("ParticleEmitter") or object:IsA("Light") then object:Destroy() end
		end
		model:PivotTo(CFrame.Angles(0, math.rad(25), 0))
		model.Parent = viewport
		local _, size = model:GetBoundingBox()
		local radius = math.max(size.X, size.Y, size.Z) * 0.5
		local camera = Instance.new("Camera")
		camera.FieldOfView = 30
		local distance = radius / math.tan(math.rad(camera.FieldOfView * 0.5)) * 1.25
		camera.CFrame = CFrame.lookAt(Vector3.new(0, radius * 0.35, distance), Vector3.zero)
		camera.Parent = viewport
		viewport.CurrentCamera = camera
		return function()
			model:Destroy()
			camera:Destroy()
		end
	end, { props.RelicId })
	return e("ViewportFrame", {
		ref = viewportRef,
		Size = props.Size,
		BackgroundColor3 = Color3.fromRGB(9, 14, 23),
		BackgroundTransparency = 0,
		Ambient = Color3.fromRGB(150, 150, 165),
		LightColor = Color3.fromRGB(255, 244, 225),
		LightDirection = Vector3.new(-1, -1.4, -1),
		ImageColor3 = if props.Found then Color3.new(1, 1, 1) else Color3.fromRGB(14, 16, 24),
		ZIndex = props.ZIndex,
	}, {
		Corner = e("UICorner", { CornerRadius = UDim.new(0, 10) }),
		Unknown = if not props.Found then e("TextLabel", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(40, 40), BackgroundTransparency = 1,
			FontFace = Grimoire.Fonts.Number, Text = "?", TextSize = 34, TextColor3 = TEXT.Muted, TextStrokeColor3 = INK, TextStrokeTransparency = 0,
			ZIndex = props.ZIndex + 1,
		}) else nil,
	})
end

local function HeroIndex(props: { Profile: any, Width: number, OnClose: () -> (), InitialMode: Mode? })
	local indexMode, setIndexMode = React.useState((props.InitialMode or "HEROES") :: Mode)
	local bannerKey, setBannerKey = React.useState("PERMANENT")
	local selectedHero, setSelectedHero = React.useState(nil :: string?)
	local heroFilter, setHeroFilter = React.useState("All" :: Filter)

	local artifactCatKey, setArtifactCatKey = React.useState("ALL")
	local selectedArtifact, setSelectedArtifact = React.useState(nil :: string?)
	local artifactFilter, setArtifactFilter = React.useState("All" :: Filter)

	local relicBiome, setRelicBiome = React.useState(1)
	local selectedRelic, setSelectedRelic = React.useState(nil :: string?)
	local relicFilter, setRelicFilter = React.useState("All" :: Filter)

	local step, setStep = React.useState("banners") -- narrow layout only
	local firstButton = React.useRef(nil)
	local inTower = useInTower()

	-- ButtonB closes; the first banner gets gamepad focus.
	React.useEffect(function()
		ContextActionService:BindAction(CLOSE_ACTION, function(_, state)
			if state == Enum.UserInputState.Begin then props.OnClose() end
			return Enum.ContextActionResult.Sink
		end, false, Enum.KeyCode.ButtonB)
		if firstButton.current and GuiService:IsTenFootInterface() then
			GuiService.SelectedObject = firstButton.current
		end
		return function() ContextActionService:UnbindAction(CLOSE_ACTION) end
	end, {})

	local narrow = props.Width < 800
	local ownedHeroes = heroOwnership(props.Profile)
	local ownedArtifacts = artifactOwnership(props.Profile)
	-- "Collected" counts the discovery Codex (every template ever owned), not the current roster.
	local codex = props.Profile and props.Profile.Codex
	local function heroFound(id: string): boolean
		return ownedHeroes[id] ~= nil or DiscoveryRules.Has(codex, "Heroes", id)
	end
	local function artifactFound(id: string): boolean
		return ownedArtifacts[id] ~= nil or DiscoveryRules.Has(codex, "Artifacts", id)
	end
	local luck = SummonLuck.ForProfile(props.Profile)
	local rollLuck = RollLuck.ForProfile(props.Profile)

	-- =========================================================================
	-- TOTALS
	-- =========================================================================
	local totalHeroHave, totalHeroAll = 0, 0
	for _, b in BANNERS do
		for _, id in heroesOf(b.Banner) do
			totalHeroAll += 1
			if heroFound(id) then totalHeroHave += 1 end
		end
	end

	local totalArtifactHave, totalArtifactAll = 0, 0
	for id, _ in pairs(ArtifactCatalog.Seeds) do
		totalArtifactAll += 1
		if artifactFound(id) then totalArtifactHave += 1 end
	end

	-- =========================================================================
	-- HERO MODE CONTENT
	-- =========================================================================
	local heroEntry = BANNERS[1]
	for _, b in BANNERS do if b.Key == bannerKey then heroEntry = b end end
	local heroIds = heroesOf(heroEntry.Banner)
	local selectedHeroId = selectedHero
	if not selectedHeroId or not table.find(heroIds, selectedHeroId) then selectedHeroId = heroIds[1] end

	local heroBannerChildren: { [string]: any } = {}
	for i, b in BANNERS do
		local ids = heroesOf(b.Banner)
		local have = 0
		for _, id in ids do if heroFound(id) then have += 1 end end
		local active = b.Key == bannerKey
		local tone = Tones[b.Tone]
		heroBannerChildren["B" .. i] = Panel({
			Class = "TextButton", Text = "", AutoButtonColor = false, Selectable = true, ref = if i == 1 then firstButton else nil,
			LayoutOrder = i, Size = UDim2.new(1, 0, 0, 112), Radius = 12,
			Top = if active then tone.Top else Tones.Deep.Top, Bottom = tone.Bottom, Rail = if active then TEXT.Gold else tone.Rail,
			[React.Event.Activated] = function()
				setBannerKey(b.Key)
				setSelectedHero(nil)
				if narrow then setStep("heroes") end
			end,
		}, {
			Icon = IconAt("Summon", 40, { Position = UDim2.fromOffset(10, 10), ZIndex = 4 }),
			Title = Heavy({ Position = UDim2.fromOffset(56, 10), Size = UDim2.new(1, -66, 0, 22), MaxSize = 16, Outline = 2, Gold = active,
				TextXAlignment = Enum.TextXAlignment.Left, Text = b.Banner.Title, ZIndex = 4 }),
			Tag = Body({ Position = UDim2.fromOffset(56, 34), Size = UDim2.new(1, -66, 0, 14), TextSize = 11, TextColor3 = TEXT.Muted,
				Text = b.Tag, ZIndex = 4 }),
			Owned = Body({ Position = UDim2.fromOffset(12, 62), Size = UDim2.new(1, -24, 0, 16), TextSize = 13, TextColor3 = if have == #ids then TEXT.Gold else TEXT.Good,
				Text = if have == #ids then "Collection complete!" else string.format("Collected %d / %d", have, #ids), ZIndex = 4 }),
			Bar = bar({ Position = UDim2.fromOffset(12, 84), Size = UDim2.new(1, -24, 0, 12), ZIndex = 4 }, have / math.max(1, #ids),
				if have == #ids then TEXT.Gold else TEXT.Good),
		})
	end

	local heroCards: { [string]: any } = {}
	local heroShown = 0
	for i, id in heroIds do
		local seed = HeroCatalog.Seeds[id]
		local mine = ownedHeroes[id]
		local keep = heroFilter == "All" or (heroFilter == "Owned" and mine ~= nil) or (heroFilter == "Missing" and mine == nil)
		if seed and keep then
			heroShown += 1
			local rarityColor = Theme.RarityColor(seed.Rarity)
			local isSel = id == selectedHeroId
			heroCards["H" .. i] = Panel({
				Class = "TextButton", Text = "", AutoButtonColor = false, Selectable = true, LayoutOrder = i, Radius = 12,
				Top = Tones.Deep.Top:Lerp(rarityColor, if isSel then 0.4 else 0.22), Bottom = Tones.Deep.Bottom, Rail = if isSel then TEXT.Gold else rarityColor,
				[React.Event.Activated] = function()
					setSelectedHero(id)
					if narrow then setStep("details") end
				end,
			}, {
				Art = e("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 10), Size = UDim2.new(1, -20, 0, 110),
					BackgroundColor3 = Color3.fromRGB(9, 14, 23), ClipsDescendants = true, ZIndex = 3 }, {
					Corner = e("UICorner", { CornerRadius = UDim.new(0, 10) }),
					Ring = e("UIStroke", { Color = rarityColor, Thickness = 2.4, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
					Portrait = e(Portrait, { TemplateId = id, Archetype = seed.Archetype, Stars = seed.BaseStar, Size = UDim2.fromScale(1, 1), Dark = mine == nil }),
				}),
				Arch = IconAt(seed.Archetype, 26, { Position = UDim2.fromOffset(4, 100), ZIndex = 6 }),
				Missing = if mine == nil then Body({ AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 52), Size = UDim2.new(1, -20, 0, 18), TextSize = 13,
					TextXAlignment = Enum.TextXAlignment.Center, TextColor3 = TEXT.Muted, Text = "NOT OWNED", ZIndex = 5 }) else nil,
				Count = if mine then Panel({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -4, 0, 4), Size = UDim2.fromOffset(40, 24), Radius = 12,
					Top = Color3.fromRGB(60, 170, 90), Bottom = Color3.fromRGB(20, 90, 44), Rail = TEXT.Good, ZIndex = 6 }, {
					Text = Heavy({ Size = UDim2.fromScale(1, 1), MaxSize = 13, Outline = 1.8, Gold = false, Text = "x" .. mine.Copies, ZIndex = 8 }),
				}) else nil,
				Name = Heavy({ Position = UDim2.fromOffset(6, 126), Size = UDim2.new(1, -12, 0, 20), MaxSize = 15, Outline = 2, Gold = false, Text = seed.DisplayName, ZIndex = 4 }),
				Tier = Body({ Position = UDim2.fromOffset(6, 148), Size = UDim2.new(1, -12, 0, 16), TextSize = 12, TextXAlignment = Enum.TextXAlignment.Center,
					TextColor3 = rarityColor, Text = string.format("%s · %d★", HeroCatalog.RarityName(seed.Rarity), seed.BaseStar), ZIndex = 4 }),
			})
		end
	end
	if heroShown == 0 then
		heroCards.Empty = Body({ Size = UDim2.new(1, 0, 0, 40), TextSize = 14, TextColor3 = TEXT.Muted, TextXAlignment = Enum.TextXAlignment.Center,
			Text = if heroFilter == "Owned" then "You don't own any heroes from this banner yet." else "You own every hero on this banner!" })
	end

	local heroDetail: { [string]: any } = {}
	local heroSeed = selectedHeroId and HeroCatalog.Seeds[selectedHeroId]
	if heroSeed then
		local tier = heroSeed.Rarity or heroSeed.BaseStar
		local rarityColor = Theme.RarityColor(tier)
		local probe = { TemplateId = heroSeed.HeroId, Stars = heroSeed.BaseStar, Level = 1, QualityScalar = 1, Archetype = heroSeed.Archetype }
		local labor = StatFormulas.GetEffectiveLabor(probe, heroSeed.PreferredFacility)
		local kit = Skills.GetSkillProfile(heroSeed.HeroId, heroSeed.Archetype)
		local rates = BannerFairness.Rates(heroEntry.Banner)
		local base = rates[tier] or 0
		local lucky = if luck > 0 then SummonLuck.ApplyLuck(rates, luck)[tier] else base
		local mine = ownedHeroes[heroSeed.HeroId]
		local mult = StatBalance.HeroRarityCombatMultiplier ^ (tier - 1)
		local mirrorHero = (heroSeed :: any).Mirror == true
		local mirrorBanner = heroEntry.Mirror == true
		local function kitLine(def: any): string
			if not def then return "—" end
			return string.format("<b>%s</b> — %s", def.Name or "?", def.Description or string.format("%.0f%% damage", (def.DamageMultiplier or 1) * 100))
		end

		heroDetail.Hero = e("Frame", { LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 150), BackgroundTransparency = 1 }, {
			Art = e("Frame", { Size = UDim2.fromOffset(140, 140), BackgroundColor3 = Color3.fromRGB(9, 14, 23), ClipsDescendants = true, ZIndex = 3 }, {
				Corner = e("UICorner", { CornerRadius = UDim.new(0, 12) }),
				Ring = e("UIStroke", { Color = rarityColor, Thickness = 3, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
				Portrait = e(Portrait, { TemplateId = heroSeed.HeroId, Archetype = heroSeed.Archetype, Stars = heroSeed.BaseStar, Size = UDim2.fromScale(1, 1), Dark = mine == nil }),
			}),
			Name = Heavy({ Position = UDim2.fromOffset(152, 2), Size = UDim2.new(1, -152, 0, 30), MaxSize = 24, TextXAlignment = Enum.TextXAlignment.Left,
				Text = heroSeed.DisplayName, ZIndex = 3 }),
			Rarity = Components.Pill({ Position = UDim2.fromOffset(152, 38), Size = UDim2.fromOffset(0, 26), AutomaticSize = Enum.AutomaticSize.X, Radius = 13,
				Top = rarityColor, Bottom = rarityColor:Lerp(Color3.new(0, 0, 0), 0.35), Rail = Color3.new(1, 1, 1), ZIndex = 3 }, 12,
				{ AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 26), TextScaled = false, TextSize = 14, Outline = 2, Gold = false,
					Text = string.format("%s · %d★", string.upper(HeroCatalog.RarityName(tier)), heroSeed.BaseStar), ZIndex = 5 }),
			Arch = IconAt(heroSeed.Archetype, 30, { Position = UDim2.fromOffset(150, 72), ZIndex = 4 }),
			ArchText = Body({ Position = UDim2.fromOffset(186, 72), Size = UDim2.new(1, -186, 0, 32), TextSize = 13,
				TextWrapped = true, TextTruncate = Enum.TextTruncate.None,
				Text = string.format("%s · %s", heroSeed.Archetype, (string.gsub(ArtifactCatalog.ArchetypeWeaponType[heroSeed.Archetype] or "?", "_", " & "))), ZIndex = 3 }),
			Owned = Body({ Position = UDim2.fromOffset(152, 104), Size = UDim2.new(1, -152, 0, 34), TextSize = 13, TextWrapped = true, TextTruncate = Enum.TextTruncate.None,
				TextColor3 = if mine then TEXT.Good else TEXT.Muted,
				Text = if mine then string.format("Owned x%d · best %d★ · highest Lv.%d", mine.Copies, mine.BestStar, mine.BestLevel) else "Not owned yet", ZIndex = 3 }),
		})
		heroDetail.Stats = e("Frame", { LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 52), BackgroundTransparency = 1 }, {
			Layout = e("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
			-- A mirror hero's stats are a share of your best normal hero: show the share, not base numbers.
			HP = if mirrorHero then statTile(1, "MIRROR 1★ → 7★", string.format("%d%% → %d%%", math.round(StatFormulas.GetMirrorPercent(probe) * 100),
					math.round(StatFormulas.GetMirrorPercent({ TemplateId = heroSeed.HeroId, Stars = 7 }) * 100)), TEXT.Good)
				else statTile(1, "BASE HP", Components.Abbreviate(heroSeed.NativeHP * mult), TEXT.Good),
			ATK = if mirrorHero then statTile(2, "COPIES", "BEST HERO", Color3.fromRGB(255, 150, 120))
				else statTile(2, "BASE ATK", Components.Abbreviate(heroSeed.NativeATK * mult), Color3.fromRGB(255, 150, 120)),
			Labor = if mirrorHero then statTile(3, "LABOR", "= BEST HERO", TEXT.Gold)
				else statTile(3, "LABOR · " .. string.upper(Theme.FacilityNames[heroSeed.PreferredFacility] or "ANY"), string.format("%.1f", labor), TEXT.Gold),
		})
		heroDetail.Basic = section(4, "BASIC ATTACK", kitLine(kit and kit.Basic), 52)
		heroDetail.Special = section(5, "SPECIAL", kitLine(kit and kit.Special), 60)
		heroDetail.Skill = section(6, "SKILL", kitLine(kit and kit.Skill), 60)
		local showPity = mirrorBanner or tier >= (heroEntry.Banner.PityMinTier or 5)
		heroDetail.Odds = Panel({ LayoutOrder = 7, Size = UDim2.new(1, 0, 0, if showPity then 78 else 58), Radius = 10,
			Top = Tones.Violet.Top, Bottom = Tones.Violet.Bottom, Rail = Tones.Violet.Rail }, {
			Title = Heavy({ Position = UDim2.fromOffset(12, 8), Size = UDim2.new(1, -24, 0, 18), MaxSize = 14, Outline = 1.8, TextXAlignment = Enum.TextXAlignment.Left,
				Text = "DROP RATE", ZIndex = 3 }),
			Rate = Body({ Position = UDim2.fromOffset(12, 30), Size = UDim2.new(1, -24, 0, 18), TextSize = 14, ZIndex = 3,
				-- God's Blessing luck doesn't apply to the Robux banner.
				Text = if luck > 0 and not mirrorBanner then string.format("%.2f%%  →  <font color=\"#78FF8C\"><b>%.2f%%</b></font> with God's Blessing", base * 100, lucky * 100)
					else string.format("<b>%.2f%%</b> per summon", base * 100) }),
			Pity = if showPity then Body({ Position = UDim2.fromOffset(12, 52), Size = UDim2.new(1, -24, 0, 18), TextSize = 13, TextColor3 = TEXT.Gold,
				Text = if mirrorBanner
					then string.format("Every 10x: %s or better · Spark: pick any hero every %d pulls",
						HeroCatalog.Seeds[heroEntry.Banner.HeroesByStar[heroEntry.Banner.TenPullMinTier]].DisplayName, heroEntry.Banner.SparkPulls)
					else string.format("Legendary+ guaranteed within %d summons (pity)", heroEntry.Banner.MaxPity), ZIndex = 3 }) else nil,
		})
		-- In the tower every summon route is shut (the Store's Mirror included): a muted button that says why.
		heroDetail.Summon = button({ LayoutOrder = 8, Size = UDim2.new(1, 0, 0, 46), ZIndex = 3, Active = not inTower,
			[React.Event.Activated] = function()
				if HubPresence.InTower() then return end
				props.OnClose()
				if mirrorBanner then
					if _G.OpenRobuxShop then _G.OpenRobuxShop() end
				elseif _G.OpenFacilityHUD then _G.OpenFacilityHUD("Summoning") end
			end }, if inTower then "Slate" else "Action",
			if inTower then string.upper(TowerActionLock.ShortReason("SUMMON"))
				elseif mirrorBanner then "SUMMON IN THE STORE" else "SUMMON ON " .. string.upper(heroEntry.Banner.Title), 15)
	end

	-- =========================================================================
	-- ARTIFACT MODE CONTENT
	-- =========================================================================
	local artifactEntry = ARTIFACT_CATEGORIES[1]
	for _, cat in ARTIFACT_CATEGORIES do if cat.Key == artifactCatKey then artifactEntry = cat end end
	local artifactIds = artifactsOfCategory(artifactEntry)
	local selectedArtifactId = selectedArtifact
	if not selectedArtifactId or not table.find(artifactIds, selectedArtifactId) then selectedArtifactId = artifactIds[1] end

	local artifactCategoryChildren: { [string]: any } = {}
	for i, cat in ARTIFACT_CATEGORIES do
		local ids = artifactsOfCategory(cat)
		local have = 0
		for _, id in ids do if artifactFound(id) then have += 1 end end
		local active = cat.Key == artifactCatKey
		local tone = Tones[cat.Tone] or Tones.Slate
		artifactCategoryChildren["WCat" .. i] = Panel({
			Class = "TextButton", Text = "", AutoButtonColor = false, Selectable = true, LayoutOrder = i,
			Size = UDim2.new(1, 0, 0, 112), Radius = 12,
			Top = if active then tone.Top else Tones.Deep.Top, Bottom = tone.Bottom, Rail = if active then TEXT.Gold else tone.Rail,
			[React.Event.Activated] = function()
				setArtifactCatKey(cat.Key)
				setSelectedArtifact(nil)
				if narrow then setStep("heroes") end
			end,
		}, {
			Icon = IconAt(cat.Icon, 40, { Position = UDim2.fromOffset(10, 10), ZIndex = 4 }),
			Title = Heavy({ Position = UDim2.fromOffset(56, 10), Size = UDim2.new(1, -66, 0, 22), MaxSize = 16, Outline = 2, Gold = active,
				TextXAlignment = Enum.TextXAlignment.Left, Text = cat.Title, ZIndex = 4 }),
			Tag = Body({ Position = UDim2.fromOffset(56, 34), Size = UDim2.new(1, -66, 0, 14), TextSize = 11, TextColor3 = TEXT.Muted,
				Text = cat.Tag, ZIndex = 4 }),
			Owned = Body({ Position = UDim2.fromOffset(12, 62), Size = UDim2.new(1, -24, 0, 16), TextSize = 13, TextColor3 = if have == #ids and #ids > 0 then TEXT.Gold else TEXT.Good,
				Text = if have == #ids and #ids > 0 then "Collection complete!" else string.format("Collected %d / %d", have, #ids), ZIndex = 4 }),
			Bar = bar({ Position = UDim2.fromOffset(12, 84), Size = UDim2.new(1, -24, 0, 12), ZIndex = 4 }, have / math.max(1, #ids),
				if have == #ids and #ids > 0 then TEXT.Gold else TEXT.Good),
		})
	end

	local artifactCards: { [string]: any } = {}
	local artifactShown = 0
	for i, id in artifactIds do
		local seed = ArtifactCatalog.Seeds[id]
		local mine = ownedArtifacts[id]
		local keep = artifactFilter == "All" or (artifactFilter == "Owned" and mine ~= nil) or (artifactFilter == "Missing" and mine == nil)
		if seed and keep then
			artifactShown += 1
			local tier = seed.RarityTier or 1
			local rarityInfo = ArtifactCatalog.GetRarityInfo(tier)
			local rarityColor = Theme.RarityColor(tier)
			local isSel = id == selectedArtifactId
			artifactCards["W" .. i] = Panel({
				Class = "TextButton", Text = "", AutoButtonColor = false, Selectable = true, LayoutOrder = i, Radius = 12,
				Top = Tones.Deep.Top:Lerp(rarityColor, if isSel then 0.4 else 0.22), Bottom = Tones.Deep.Bottom, Rail = if isSel then TEXT.Gold else rarityColor,
				[React.Event.Activated] = function()
					setSelectedArtifact(id)
					if narrow then setStep("details") end
				end,
			}, {
				Art = e("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 10), Size = UDim2.new(1, -20, 0, 110),
					BackgroundColor3 = Color3.fromRGB(9, 14, 23), ClipsDescendants = true, ZIndex = 3 }, {
					Corner = e("UICorner", { CornerRadius = UDim.new(0, 10) }),
					Ring = e("UIStroke", { Color = rarityColor, Thickness = 2.4, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
					Preview = e(ArtifactPreviewBox, { TemplateId = id, Archetype = seed.Type, Size = UDim2.fromScale(1, 1), ZIndex = 4 }),
				}),
				Arch = IconAt(seed.Type, 26, { Position = UDim2.fromOffset(4, 100), ZIndex = 6 }),
				Missing = if mine == nil then Body({ AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 52), Size = UDim2.new(1, -20, 0, 18), TextSize = 13,
					TextXAlignment = Enum.TextXAlignment.Center, TextColor3 = TEXT.Muted, Text = "NOT OWNED", ZIndex = 5 }) else nil,
				Count = if mine then Panel({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -4, 0, 4), Size = UDim2.fromOffset(40, 24), Radius = 12,
					Top = Color3.fromRGB(60, 170, 90), Bottom = Color3.fromRGB(20, 90, 44), Rail = TEXT.Good, ZIndex = 6 }, {
					Text = Heavy({ Size = UDim2.fromScale(1, 1), MaxSize = 13, Outline = 1.8, Gold = false, Text = "x" .. mine.Copies, ZIndex = 8 }),
				}) else nil,
				Name = Heavy({ Position = UDim2.fromOffset(6, 126), Size = UDim2.new(1, -12, 0, 20), MaxSize = 15, Outline = 2, Gold = false, Text = seed.DisplayName, ZIndex = 4 }),
				Tier = Body({ Position = UDim2.fromOffset(6, 148), Size = UDim2.new(1, -12, 0, 16), TextSize = 12, TextXAlignment = Enum.TextXAlignment.Center,
					TextColor3 = rarityColor, Text = string.format("%s · %s", rarityInfo.Name, seed.Variant or "Standard"), ZIndex = 4 }),
			})
		end
	end
	if artifactShown == 0 then
		artifactCards.Empty = Body({ Size = UDim2.new(1, 0, 0, 40), TextSize = 14, TextColor3 = TEXT.Muted, TextXAlignment = Enum.TextXAlignment.Center,
			Text = if artifactFilter == "Owned" then "You don't own any artifacts from this category yet." else "You own every artifact in this category!" })
	end

	local artifactDetail: { [string]: any } = {}
	local artifactSeed = selectedArtifactId and ArtifactCatalog.Seeds[selectedArtifactId]
	if artifactSeed then
		local tier = artifactSeed.RarityTier or 1
		local rarityInfo = ArtifactCatalog.GetRarityInfo(tier)
		local rarityColor = Theme.RarityColor(tier)
		local mine = ownedArtifacts[artifactSeed.TemplateId]
		local stats = ArtifactCatalog.GetStatBreakdown(artifactSeed.TemplateId, 1, tier)
		local power = stats.Power
		local dmgMult = stats.DamageMultiplier
		local speedBonus = stats["Attack Speed"]

		artifactDetail.Header = e("Frame", { LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 150), BackgroundTransparency = 1 }, {
			Art = e("Frame", { Size = UDim2.fromOffset(140, 140), BackgroundColor3 = Color3.fromRGB(9, 14, 23), ClipsDescendants = true, ZIndex = 3 }, {
				Corner = e("UICorner", { CornerRadius = UDim.new(0, 12) }),
				Ring = e("UIStroke", { Color = rarityColor, Thickness = 3, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
				Preview = e(ArtifactPreviewBox, { TemplateId = artifactSeed.TemplateId, Archetype = artifactSeed.Type, Size = UDim2.fromScale(1, 1), ZIndex = 4 }),
			}),
			Name = Heavy({ Position = UDim2.fromOffset(152, 2), Size = UDim2.new(1, -152, 0, 30), MaxSize = 24, TextXAlignment = Enum.TextXAlignment.Left,
				Text = artifactSeed.DisplayName, ZIndex = 3 }),
			Rarity = Components.Pill({ Position = UDim2.fromOffset(152, 38), Size = UDim2.fromOffset(0, 26), AutomaticSize = Enum.AutomaticSize.X, Radius = 13,
				Top = rarityColor, Bottom = rarityColor:Lerp(Color3.new(0, 0, 0), 0.35), Rail = Color3.new(1, 1, 1), ZIndex = 3 }, 12,
				{ AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 26), TextScaled = false, TextSize = 14, Outline = 2, Gold = false,
					Text = string.format("%s · %s", string.upper(rarityInfo.Name), string.upper(artifactSeed.Variant or "Standard")), ZIndex = 5 }),
			Arch = IconAt(artifactSeed.Type, 30, { Position = UDim2.fromOffset(150, 72), ZIndex = 4 }),
			ArchText = Body({ Position = UDim2.fromOffset(186, 72), Size = UDim2.new(1, -186, 0, 32), TextSize = 13,
				TextWrapped = true, TextTruncate = Enum.TextTruncate.None,
				Text = string.format("%s Archetype", string.gsub(artifactSeed.Type, "_", " & ")), ZIndex = 3 }),
			Owned = Body({ Position = UDim2.fromOffset(152, 104), Size = UDim2.new(1, -152, 0, 34), TextSize = 13, TextWrapped = true, TextTruncate = Enum.TextTruncate.None,
				TextColor3 = if mine then TEXT.Good else TEXT.Muted,
				Text = if mine then string.format("Owned x%d · best %d★ · highest Tier %d", mine.Copies, mine.BestStar, mine.BestRarity) else "Not owned yet", ZIndex = 3 }),
		})

		artifactDetail.Stats = e("Frame", { LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 52), BackgroundTransparency = 1 }, {
			Layout = e("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
			Power = statTile(1, "BASE POWER", Components.Abbreviate(power), TEXT.Gold),
			Mult = statTile(2, "DMG MULT", string.format("%.2fx", dmgMult), Color3.fromRGB(255, 150, 120)),
			Speed = statTile(3, "ATK SPEED", string.format("+%.1f%%", speedBonus), TEXT.Good),
		})

		artifactDetail.Description = section(3, "LORE & CONCEPT ART", artifactSeed.Description or "—", 52)
		artifactDetail.Wielders = section(4, "COMPATIBLE HEROES", WIELDERS_BY_TYPE[artifactSeed.Type] or "All heroes of this archetype", 40)
		artifactDetail.Acquisition = section(5, "ACQUISITION", acquisitionText(artifactSeed, rollLuck), 66)

		artifactDetail.Action = button({ LayoutOrder = 6, Size = UDim2.new(1, 0, 0, 46), ZIndex = 3, Active = not inTower,
			[React.Event.Activated] = function()
				if HubPresence.InTower() then return end
				props.OnClose()
				if _G.OpenMasterModal then
					_G.OpenMasterModal("BLACKSMITH")
				elseif _G.OpenFacilityHUD then
					_G.OpenFacilityHUD("Blacksmith")
				end
			end }, if inTower then "Slate" else "Action",
			if inTower then string.upper(TowerActionLock.ShortReason("FORGE")) else "OPEN FORGE SMELTER", 15)
	end


	-- =========================================================================
	-- RELIC MODE CONTENT
	-- =========================================================================
	local relicBiomes = RelicIndexRules.Biomes(codex)
	local totalRelicHave, totalRelicAll = 0, 0
	for _, biome in relicBiomes do
		totalRelicHave += biome.Found
		totalRelicAll += biome.Total
	end
	local relicEntry = relicBiomes[math.clamp(relicBiome, 1, #relicBiomes)]
	local selectedRelicEntry = relicEntry.Entries[1]
	for _, entry in relicEntry.Entries do
		if entry.Id == selectedRelic then selectedRelicEntry = entry end
	end

	local relicBiomeChildren: { [string]: any } = {}
	for i, biome in relicBiomes do
		local active = biome.Index == relicEntry.Index
		local complete = biome.Found == biome.Total
		local tone = Tones[RELIC_TIER_TONES[((i - 1) % #RELIC_TIER_TONES) + 1]] or Tones.Slate
		relicBiomeChildren["Biome" .. i] = Panel({
			Class = "TextButton", Text = "", AutoButtonColor = false, Selectable = true, LayoutOrder = i,
			Size = UDim2.new(1, 0, 0, 96), Radius = 12,
			Top = if active then tone.Top else Tones.Deep.Top, Bottom = tone.Bottom, Rail = if active then TEXT.Gold else tone.Rail,
			[React.Event.Activated] = function()
				setRelicBiome(biome.Index)
				setSelectedRelic(nil)
				if narrow then setStep("heroes") end
			end,
		}, {
			Title = Heavy({ Position = UDim2.fromOffset(12, 8), Size = UDim2.new(1, -24, 0, 22), MaxSize = 16, Outline = 2, Gold = active,
				TextXAlignment = Enum.TextXAlignment.Left, Text = string.upper(biome.Name), ZIndex = 4 }),
			Tag = Body({ Position = UDim2.fromOffset(12, 32), Size = UDim2.new(1, -24, 0, 14), TextSize = 11, TextColor3 = TEXT.Muted,
				Text = string.upper(RelicIndexRules.FloorText(biome)) .. " · 4 RELICS", ZIndex = 4 }),
			Owned = Body({ Position = UDim2.fromOffset(12, 50), Size = UDim2.new(1, -24, 0, 16), TextSize = 13, TextColor3 = if complete then TEXT.Gold else TEXT.Good,
				Text = if complete then "Collection complete!" else string.format("Banked %d / %d", biome.Found, biome.Total), ZIndex = 4 }),
			Bar = bar({ Position = UDim2.fromOffset(12, 72), Size = UDim2.new(1, -24, 0, 12), ZIndex = 4 }, biome.Found / math.max(1, biome.Total),
				if complete then TEXT.Gold else TEXT.Good),
		})
	end

	local relicCards: { [string]: any } = {}
	local relicShown = 0
	for i, entry in relicEntry.Entries do
		local keep = relicFilter == "All" or (relicFilter == "Owned" and entry.Found) or (relicFilter == "Missing" and not entry.Found)
		if keep then
			relicShown += 1
			local color = if entry.Found then entry.Spec.Color else Color3.fromRGB(90, 96, 112)
			local isSel = entry.Id == selectedRelicEntry.Id
			relicCards["R" .. i] = Panel({
				Class = "TextButton", Text = "", AutoButtonColor = false, Selectable = true, LayoutOrder = i, Radius = 12,
				Top = Tones.Deep.Top:Lerp(color, if isSel then 0.4 else 0.22), Bottom = Tones.Deep.Bottom, Rail = if isSel then TEXT.Gold else color,
				[React.Event.Activated] = function()
					setSelectedRelic(entry.Id)
					if narrow then setStep("details") end
				end,
			}, {
				Art = e("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 10), Size = UDim2.new(1, -20, 0, 110),
					BackgroundTransparency = 1, ZIndex = 3 }, {
					Ring = e("UIStroke", { Color = color, Thickness = 2.4, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
					Corner = e("UICorner", { CornerRadius = UDim.new(0, 10) }),
					Preview = e(RelicPreviewBox, { RelicId = entry.Id, Found = entry.Found, Size = UDim2.fromScale(1, 1), ZIndex = 4 }),
				}),
				Count = if entry.Found then Panel({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -4, 0, 4), Size = UDim2.fromOffset(48, 24), Radius = 12,
					Top = Color3.fromRGB(60, 170, 90), Bottom = Color3.fromRGB(20, 90, 44), Rail = TEXT.Good, ZIndex = 6 }, {
					Text = Heavy({ Size = UDim2.fromScale(1, 1), MaxSize = 13, Outline = 1.8, Gold = false, Text = "x" .. Components.Abbreviate(entry.Banked), ZIndex = 8 }),
				}) else nil,
				Name = Heavy({ Position = UDim2.fromOffset(6, 126), Size = UDim2.new(1, -12, 0, 20), MaxSize = 15, Outline = 2, Gold = false,
					Text = if entry.Found then entry.Spec.DisplayName else "Undiscovered", ZIndex = 4 }),
				Tier = Body({ Position = UDim2.fromOffset(6, 148), Size = UDim2.new(1, -12, 0, 16), TextSize = 12, TextXAlignment = Enum.TextXAlignment.Center,
					TextColor3 = color, Text = RELIC_TIER_TAGS[entry.Tier] or "", ZIndex = 4 }),
			})
		end
	end
	if relicShown == 0 then
		relicCards.Empty = Body({ Size = UDim2.new(1, 0, 0, 40), TextSize = 14, TextColor3 = TEXT.Muted, TextXAlignment = Enum.TextXAlignment.Center,
			Text = if relicFilter == "Owned" then "Bank a relic from this biome to add it here." else "You have banked every relic from this biome!" })
	end

	local relicDetail: { [string]: any } = {}
	do
		local entry = selectedRelicEntry
		local spec = entry.Spec
		local found = entry.Found
		local color = if found then spec.Color else Color3.fromRGB(90, 96, 112)
		local payout = RelicIndexRules.Payout(spec)
		local function range(r: { Min: number, Max: number }): string
			return if r.Min == r.Max then StatBalance.Format(r.Min) else StatBalance.Format(r.Min) .. "–" .. StatBalance.Format(r.Max)
		end
		relicDetail.Header = e("Frame", { LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 150), BackgroundTransparency = 1 }, {
			Art = e("Frame", { Size = UDim2.fromOffset(140, 140), BackgroundTransparency = 1, ZIndex = 3 }, {
				Corner = e("UICorner", { CornerRadius = UDim.new(0, 12) }),
				Ring = e("UIStroke", { Color = color, Thickness = 3, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
				Preview = e(RelicPreviewBox, { RelicId = entry.Id, Found = found, Size = UDim2.fromScale(1, 1), ZIndex = 4 }),
			}),
			Name = Heavy({ Position = UDim2.fromOffset(152, 2), Size = UDim2.new(1, -152, 0, 30), MaxSize = 22, TextXAlignment = Enum.TextXAlignment.Left,
				Text = if found then spec.DisplayName else "Undiscovered relic", ZIndex = 3 }),
			Tier = Components.Pill({ Position = UDim2.fromOffset(152, 38), Size = UDim2.fromOffset(0, 26), AutomaticSize = Enum.AutomaticSize.X, Radius = 13,
				Top = color, Bottom = color:Lerp(Color3.new(0, 0, 0), 0.35), Rail = Color3.new(1, 1, 1), ZIndex = 3 }, 12,
				{ AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 26), TextScaled = false, TextSize = 14, Outline = 2, Gold = false,
					Text = RELIC_TIER_TAGS[entry.Tier] or "", ZIndex = 5 }),
			Biome = Body({ Position = UDim2.fromOffset(152, 72), Size = UDim2.new(1, -152, 0, 32), TextSize = 13, TextWrapped = true, TextTruncate = Enum.TextTruncate.None,
				Text = string.format("%s · %s", relicEntry.Name, RelicIndexRules.FloorText(relicEntry)), ZIndex = 3 }),
			Banked = Body({ Position = UDim2.fromOffset(152, 104), Size = UDim2.new(1, -152, 0, 34), TextSize = 13, TextWrapped = true, TextTruncate = Enum.TextTruncate.None,
				TextColor3 = if found then TEXT.Good else TEXT.Muted,
				Text = if found then string.format("Banked x%s", Components.Abbreviate(entry.Banked)) else "Bank one to add it to your index", ZIndex = 3 }),
		})
		relicDetail.Payout = e("Frame", { LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 52), BackgroundTransparency = 1 }, {
			Layout = e("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
			Gold = statTile(1, "GOLD", range(payout.Gold), TEXT.Gold),
			Gems = statTile(2, "GEMS", range(payout.Gems), Color3.fromRGB(120, 210, 255)),
			Stones = statTile(3, "PROMO STONES", tostring(payout.Stones), TEXT.Good),
		})
		relicDetail.Description = section(3, "DESCRIPTION", if found then spec.VisualDescription else "Bank this relic to reveal it.", 52)
		relicDetail.Source = section(4, "DROPPED BY", RelicIndexRules.Sources[spec.BaseTierId] or "Any enemy.", 40)
		relicDetail.Carry = section(5, "HAULING", RelicIndexRules.CarryText(spec), 54)
		relicDetail.Note = section(6, "PAYOUT", "From the biome's first floor to its last, before the Market, Friend Boost, potions and your climb streak.", 54)
	end

	-- =========================================================================
	-- COLUMNS ASSEMBLY
	-- =========================================================================
	local relics = indexMode == "RELICS"
	local activeFilter = if indexMode == "HEROES" then heroFilter elseif relics then relicFilter else artifactFilter
	local setActiveFilter = if indexMode == "HEROES" then setHeroFilter elseif relics then setRelicFilter else setArtifactFilter
	local filterChips: { [string]: any } = { Layout = e("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Right,
		Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }) }
	for order, key in { "All", "Owned", "Missing" } do
		-- Relics are banked, not owned: the middle chip reads FOUND.
		local chipLabel = if relics and key == "Owned" then "FOUND" else string.upper(key)
		filterChips[key] = button({ LayoutOrder = order, Size = UDim2.fromOffset(if key == "Missing" then 84 else 70, 26), ZIndex = 4,
			[React.Event.Activated] = function() setActiveFilter(key :: Filter) end }, if activeFilter == key then "Gold" else "Slate", chipLabel, 12)
	end

	local leftTitle = if indexMode == "HEROES" then "BANNERS" elseif relics then "BIOMES" else "CATEGORIES"
	local leftScrollerContent = if indexMode == "HEROES" then heroBannerChildren elseif relics then relicBiomeChildren else artifactCategoryChildren
	local midTitle = if indexMode == "HEROES" then string.upper(heroEntry.Banner.Title) elseif relics then string.upper(relicEntry.Name) else string.upper(artifactEntry.Title)
	local midCards = if indexMode == "HEROES" then heroCards elseif relics then relicCards else artifactCards
	local rightTitle = if indexMode == "HEROES" then "HERO DETAILS" elseif relics then "RELIC DETAILS" else "ARTIFACT DETAILS"
	local rightDetail = if indexMode == "HEROES" then heroDetail elseif relics then relicDetail else artifactDetail

	local leftCol = column(1, if narrow then UDim.new(1, 0) else UDim.new(0.22, -8), leftTitle, nil,
		scroller(leftScrollerContent, e("UIListLayout", { Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder })))
	local midCol = column(2, if narrow then UDim.new(1, 0) else UDim.new(0.42, -8), midTitle, {
		Filter = e("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 8), Size = UDim2.fromOffset(240, 26), BackgroundTransparency = 1, ZIndex = 3 }, filterChips),
	}, scroller(midCards, e("UIGridLayout", { CellSize = UDim2.fromOffset(150, 172), CellPadding = UDim2.fromOffset(10, 10), SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = Enum.HorizontalAlignment.Center })))
	local rightCol = column(3, if narrow then UDim.new(1, 0) else UDim.new(0.36, 0), rightTitle, nil,
		scroller(rightDetail, e("UIListLayout", { Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder })))

	local body: { [string]: any }
	if narrow then
		body = {
			Layout = e("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal }),
			Only = if step == "banners" then leftCol elseif step == "heroes" then midCol else rightCol,
		}
	else
		body = {
			Layout = e("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }),
			Left = leftCol,
			Mid = midCol,
			Right = rightCol,
		}
	end

	local windowTitle = if indexMode == "HEROES" then "HERO INDEX" elseif relics then "RELIC INDEX" else "ARTIFACT INDEX"
	local collectedText = if indexMode == "HEROES"
		then string.format("Collected %d / %d heroes", totalHeroHave, totalHeroAll)
		elseif relics then string.format("Banked %d / %d relics", totalRelicHave, totalRelicAll)
		else string.format("Collected %d / %d artifacts", totalArtifactHave, totalArtifactAll)
	local collectedFraction = if indexMode == "HEROES"
		then totalHeroHave / math.max(1, totalHeroAll)
		elseif relics then totalRelicHave / math.max(1, totalRelicAll)
		else totalArtifactHave / math.max(1, totalArtifactAll)
	local tabWidth = if narrow then 84 else 106

	return e("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(6, 10, 16),
		BackgroundTransparency = 1,
		Active = true,
		ZIndex = 20,
	}, {
		Window = Panel({
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.new(1, -24, 1, -24),
			Radius = 16,
			Active = true,
		}, {
			Max = e("UISizeConstraint", { MaxSize = Vector2.new(1200, 740) }),
			Pop = e(WindowScale, { Window = "Index" }),
			TitleIcon = IconAt("Index", 50, { Position = UDim2.fromOffset(18, 10), ZIndex = 3 }),
			Title = Heavy({ Position = UDim2.fromOffset(78, 12), Size = UDim2.fromOffset(300, 30), MaxSize = 28, TextXAlignment = Enum.TextXAlignment.Left,
				Text = windowTitle, ZIndex = 3 }),
			-- The collection count sits inside its bar, under the title (on narrow screens, text only).
			Collected = if narrow then Body({ Position = UDim2.fromOffset(80, 42), Size = UDim2.fromOffset(300, 16), TextSize = 13, TextColor3 = TEXT.Muted, ZIndex = 3,
				Text = collectedText }) else nil,
			CollectedBar = if not narrow then bar({ Name = "CollectedBar", Position = UDim2.fromOffset(80, 44), Size = UDim2.fromOffset(260, 20), ZIndex = 3 },
				collectedFraction, TEXT.Gold, collectedText) else nil,
			ModeTabs = e("Frame", {
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.new(1, if narrow then -76 else -76, 0, 16),
				Size = UDim2.fromOffset(3 * tabWidth + 16, 38),
				BackgroundTransparency = 1,
				ZIndex = 4,
			}, {
				Layout = e("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8), HorizontalAlignment = Enum.HorizontalAlignment.Right,
					SortOrder = Enum.SortOrder.LayoutOrder }),
				Heroes = button({
					LayoutOrder = 1,
					Size = UDim2.fromOffset(tabWidth, 34),
					ZIndex = 4,
					[React.Event.Activated] = function()
						setIndexMode("HEROES")
						if narrow then setStep("banners") end
					end,
				}, if indexMode == "HEROES" then "Gold" else "Slate", "HEROES", 13),
				Artifacts = button({
					LayoutOrder = 2,
					Size = UDim2.fromOffset(tabWidth, 34),
					ZIndex = 4,
					[React.Event.Activated] = function()
						setIndexMode("ARTIFACTS")
						if narrow then setStep("banners") end
					end,
				}, if indexMode == "ARTIFACTS" then "Gold" else "Slate", "ARTIFACTS", 13),
				Relics = button({
					LayoutOrder = 3,
					Size = UDim2.fromOffset(tabWidth, 34),
					ZIndex = 4,
					[React.Event.Activated] = function()
						setIndexMode("RELICS")
						if narrow then setStep("banners") end
					end,
				}, if relics then "Gold" else "Slate", "RELICS", 13),
			}),
			Back = if narrow and step ~= "banners" then button({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -(76 + 3 * tabWidth + 16 + 8), 0, 16), Size = UDim2.fromOffset(96, 38), ZIndex = 5,
				[React.Event.Activated] = function() setStep(if step == "details" then "heroes" else "banners") end }, "Slate", "‹ BACK", 14) else nil,
			Close = Panel({
				Class = "TextButton", Text = "", AutoButtonColor = false, Selectable = true, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -18, 0, 16),
				Size = UDim2.fromOffset(44, 40), Radius = 10, Top = Tones.Crimson.Top, Bottom = Tones.Crimson.Bottom, Rail = Tones.Crimson.Rail, ZIndex = 4,
				[React.Event.Activated] = function() props.OnClose() end,
			}, {
				X = IconAt("Close", 18, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), ZIndex = 6 }),
			}),
			Body = e("Frame", { Position = UDim2.fromOffset(16, 70), Size = UDim2.new(1, -32, 1, -86), BackgroundTransparency = 1, ZIndex = 2 }, body),
		}),
	})
end

return HeroIndex
