--!strict
-- StarterPlayerScripts/UI/Hud/ShopPanel.luau
-- Robux Store (Phase 5), drawn in Gilded Grimoire. Offers come from ShopConfig:
--   * Featured LIMITED pack: the limited banner's top heroes (top tier shown largest, with Squad
--     Power), and Buy 1 / Buy 5 / Buy 10 summon offers (10 shows its struck-through price).
--   * The Gilded Mirror: its five mirror heroes with their mirror share, the full odds, Buy 1 / Buy 10,
--     and the Spark counter with a pick of any hero once 80 pulls are banked (docs/gilded-mirror-plan.md).
--   * Gem and Gold rows: drawn currency art, amount, bonus tag and a Robux price button.
-- Prices are read live from MarketplaceService; offers with ProductId 0 show COMING SOON. Summon
-- packs are hidden for players who may not buy paid random items. Purchases are granted by the
-- server (ShopService); the result arrives as a toast and a profile sync. Both summon banners carry
-- BannerFx motion (motes, rail pulse, shimmer, sparkles, a breathing featured hero, shining 10x buttons).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MarketplaceService = game:GetService("MarketplaceService")
local PolicyService = game:GetService("PolicyService")
local Players = game:GetService("Players")
local ContextActionService = game:GetService("ContextActionService")
local TweenService = game:GetService("TweenService")

local React = require(ReplicatedStorage:WaitForChild("Packages"):WaitForChild("React"))
local Shared = ReplicatedStorage:WaitForChild("Shared")
local ShopConfig = require(Shared:WaitForChild("Config"):WaitForChild("ShopConfig"))
local HeroCatalog = require(Shared:WaitForChild("Config"):WaitForChild("HeroCatalog"))
local ArtifactCatalog = require(Shared:WaitForChild("Config"):WaitForChild("ArtifactCatalog"))
local WeaponVfxConfig = require(Shared:WaitForChild("Config"):WaitForChild("WeaponVfxConfig"))
local AnvilBanner = require(Shared:WaitForChild("Util"):WaitForChild("AnvilBanner"))
local StatFormulas = require(Shared:WaitForChild("Util"):WaitForChild("StatFormulas"))
local Grimoire = require(Shared:WaitForChild("Util"):WaitForChild("GildedGrimoire"))
local Portrait = require(script.Parent:WaitForChild("Portrait"))
local ArtifactPreview = require(script.Parent.Parent:WaitForChild("ArtifactPreview"))
local Theme = require(script.Parent:WaitForChild("Theme"))
local Components = require(script.Parent:WaitForChild("Components"))
local WindowScale = require(script.Parent.Parent:WaitForChild("WindowScale"))
local BannerFx = require(script.Parent:WaitForChild("BannerFx"))

local e = React.createElement
local Panel = Components.Panel
local Heavy = Components.HeavyLabel
local Body = Components.Body
local IconAt = Components.IconAt
local Tones = Grimoire.Tones
local TEXT = Grimoire.Text
local INK = Grimoire.Ink
local LocalPlayer = Players.LocalPlayer
local CLOSE_ACTION = "RobuxShopClose"

-- Live Robux prices, fetched once per product or game pass (supports Regional Pricing).
local priceCache: { [string]: number } = {}
local function fetchLivePrice(assetId: number, infoType: Enum.InfoType, fallback: number): number
	if assetId == 0 then return fallback end
	local cacheKey = tostring(infoType.Value) .. ":" .. tostring(assetId)
	local cached = priceCache[cacheKey]
	if cached then return cached end
	local ok, info = pcall(function()
		local fn = (MarketplaceService :: any).GetProductInfoAsync or MarketplaceService.GetProductInfo
		return fn(MarketplaceService, assetId, infoType)
	end)
	local price = if ok and info and (info :: any).PriceInRobux then (info :: any).PriceInRobux else fallback
	priceCache[cacheKey] = price
	return price
end

local function livePrice(offer: ShopConfig.Offer): number
	return fetchLivePrice(offer.ProductId, Enum.InfoType.Product, offer.RobuxPrice)
end

local function inkNumber(props: { [string]: any })
	local base: { [string]: any } = { BackgroundTransparency = 1, FontFace = Grimoire.Fonts.Number, TextColor3 = Color3.new(1, 1, 1), TextScaled = true }
	local max = props.MaxSize or 24
	for k, v in props do if k ~= "MaxSize" then base[k] = v end end
	return e("TextLabel", base, {
		Limit = e("UITextSizeConstraint", { MaxTextSize = max }),
		Ink = e("UIStroke", { Color = INK, Thickness = 2.4, LineJoinMode = Enum.LineJoinMode.Round }),
	})
end

-- The Robux price button: drawn Robux mark + price; disabled (COMING SOON) until a ProductId is set.
local function PriceButton(props: { Offer: ShopConfig.Offer, Tone: string?, Size: UDim2, Position: UDim2?, AnchorPoint: Vector2?, LayoutOrder: number?, Shine: boolean?, OnBuy: (ShopConfig.Offer) -> () })
	local offer = props.Offer
	local live = offer.ProductId ~= 0
	local price, setPrice = React.useState(offer.RobuxPrice)
	local scaleRef = React.useRef(nil)
	React.useEffect(function()
		if not live then return end
		task.spawn(function() setPrice(livePrice(offer)) end)
	end, { offer.ProductId })
	local t = Tones[if live then (props.Tone or "Gold") else "Slate"]
	return Panel({
		Class = "TextButton", Text = "", AutoButtonColor = false, Selectable = true,
		Size = props.Size, Position = props.Position, AnchorPoint = props.AnchorPoint, LayoutOrder = props.LayoutOrder,
		Radius = 12, Top = t.Top, Bottom = t.Bottom, Rail = t.Rail, ZIndex = 6,
		[React.Event.Activated] = function() props.OnBuy(offer) end,
		[React.Event.MouseEnter] = function()
			if live and scaleRef.current then TweenService:Create(scaleRef.current, TweenInfo.new(0.12, Enum.EasingStyle.Back), { Scale = 1.06 }):Play() end
		end,
		[React.Event.MouseLeave] = function()
			if scaleRef.current then TweenService:Create(scaleRef.current, TweenInfo.new(0.12), { Scale = 1 }):Play() end
		end,
	}, {
		Scale = e("UIScale", { ref = scaleRef }),
		Shine = if props.Shine then e(BannerFx.Shine, { Radius = 12, ZIndex = 9, Period = 2.6 }) else nil,
		Row = e("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 7 }, {
			Layout = e("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Center,
				VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
			Mark = if live then IconAt("Robux", 26, { LayoutOrder = 1, ZIndex = 8 }) else IconAt("Lock", 22, { LayoutOrder = 1, ZIndex = 8 }),
			Price = if live then inkNumber({ LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 30), TextScaled = false, TextSize = 24,
				Text = tostring(price), ZIndex = 8 })
				else Heavy({ LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 24), MaxSize = 15, Outline = 2, Gold = false, TextColor3 = Color3.fromRGB(148, 163, 184), Text = "COMING SOON", ZIndex = 8 }),
		}),
	})
end

-- A featured hero tile: portrait in a rarity frame, name above, Squad Power below.
local function heroTile(order: number, heroId: string, big: boolean)
	local seed = HeroCatalog.Seeds[heroId]
	if not seed then return nil end
	local rarity = Theme.RarityColor(seed.Rarity)
	local probe = { TemplateId = seed.HeroId, Stars = seed.BaseStar, Level = 1, QualityScalar = 1, Archetype = seed.Archetype }
	-- A mirror hero has no power of its own: show the share of your best hero it copies instead.
	local mirror = (seed :: any).Mirror == true
	local power = if mirror then 0 else StatFormulas.GetHeroPower(probe)
	return e("Frame", { LayoutOrder = order, Size = if big then UDim2.fromOffset(196, 236) else UDim2.fromOffset(142, 196), BackgroundTransparency = 1 }, {
		Breathe = if big then e(BannerFx.Breathe, { Amount = 0.035, Period = 2.6 }) else nil,
		Name = Heavy({ Size = UDim2.new(1, 0, 0, if big then 26 else 22), MaxSize = if big then 20 else 16, Outline = 2.2, Gold = big,
			TextColor3 = if big then Color3.new(1, 1, 1) else Color3.fromRGB(255, 190, 170), Text = seed.DisplayName, ZIndex = 6 }),
		Frame = Panel({ Position = UDim2.fromOffset(0, if big then 30 else 26), Size = UDim2.new(1, 0, 1, if big then -30 else -26), Radius = 14,
			Top = Tones.Deep.Top:Lerp(rarity, if big then 0.55 else 0.35), Bottom = Tones.Crimson.Bottom, Rail = rarity, ZIndex = 5 }, {
			Art = e("Frame", { Position = UDim2.fromOffset(8, 8), Size = UDim2.new(1, -16, 1, -48), BackgroundTransparency = 1, ClipsDescendants = true, ZIndex = 6 }, {
				Corner = e("UICorner", { CornerRadius = UDim.new(0, 10) }),
				Portrait = e(Portrait, { TemplateId = seed.HeroId, Archetype = seed.Archetype, Stars = seed.BaseStar, Size = UDim2.fromScale(1, 1) }),
			}),
			Rarity = Body({ AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -24), Size = UDim2.new(1, -12, 0, 16), TextSize = 12,
				TextXAlignment = Enum.TextXAlignment.Center, TextColor3 = rarity, Text = string.format("%s · %d★", HeroCatalog.RarityName(seed.Rarity), seed.BaseStar), ZIndex = 7 }),
			Power = inkNumber({ AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -4), Size = UDim2.new(1, -12, 0, 22), MaxSize = if big then 22 else 18,
				TextColor3 = TEXT.Good, Text = if mirror then tostring(math.round(StatFormulas.GetMirrorPercent(probe) * 100)) .. "% MIRROR"
					else Components.Abbreviate(power) .. " PWR", ZIndex = 7 }),
		}),
	})
end

-- A Gilded Anvil weapon tile: 3D EditableMesh preview in a selectable Focus frame.
local function AnvilWeaponTile(props: { Order: number, WeaponId: string, Focused: boolean, OnSelectFocus: (string) -> () })
	local seed = ArtifactCatalog.Seeds[props.WeaponId]
	local viewportHost = React.useRef(nil :: Frame?)
	React.useEffect(function()
		local host = viewportHost.current
		if host then
			ArtifactPreview.Show(host, props.WeaponId)
		end
	end, { props.WeaponId })
	if not seed then return nil end

	local vfxProfile = WeaponVfxConfig.GetProfile(props.WeaponId, 8)
	local accent = vfxProfile.Color
	local gilt = Color3.fromRGB(255, 218, 92)
	local rail = if props.Focused then gilt else accent:Lerp(TEXT.Muted, 0.35)
	local shortArchetype = string.gsub(seed.Type, "_", " & ")

	return Panel({
		Class = "TextButton", Text = "", AutoButtonColor = false, Selectable = true,
		LayoutOrder = props.Order, Size = UDim2.fromOffset(146, 206), Radius = 14,
		Top = Tones.Deep.Top:Lerp(if props.Focused then gilt else accent, if props.Focused then 0.42 else 0.25),
		Bottom = Tones.Deep.Bottom, Rail = rail, ZIndex = 5,
		[React.Event.Activated] = function() props.OnSelectFocus(seed.Type) end,
	}, {
		FocusBreathe = if props.Focused then e(BannerFx.Breathe, { Amount = 0.04, Period = 2.0 }) else nil,
		Badge = Panel({
			AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, -9),
			Size = UDim2.fromOffset(92, 20), Radius = 10,
			Top = if props.Focused then gilt else Tones.Slate.Top,
			Bottom = if props.Focused then Color3.fromRGB(196, 128, 28) else Tones.Slate.Bottom,
			Rail = if props.Focused then Color3.fromRGB(255, 248, 210) else Tones.Slate.Rail, ZIndex = 8,
		}, {
			Text = Heavy({ Size = UDim2.fromScale(1, 1), MaxSize = 11, Outline = 2, Gold = false,
				TextColor3 = if props.Focused then INK else TEXT.Parchment,
				Text = if props.Focused then "40% FOCUS" else "12%", ZIndex = 9 }),
		}),
		Name = Heavy({ Position = UDim2.fromOffset(6, 14), Size = UDim2.new(1, -12, 0, 20), MaxSize = 14, Outline = 2,
			Gold = props.Focused, TextColor3 = if props.Focused then Color3.new(1, 1, 1) else accent:Lerp(Color3.new(1, 1, 1), 0.35),
			Text = seed.DisplayName, ZIndex = 7 }),
		Art = e("Frame", {
			ref = viewportHost,
			Position = UDim2.fromOffset(10, 38), Size = UDim2.new(1, -20, 0, 122),
			BackgroundColor3 = Color3.fromRGB(9, 14, 23), BackgroundTransparency = 0.3, ClipsDescendants = true, ZIndex = 6,
		}, {
			Corner = e("UICorner", { CornerRadius = UDim.new(0, 10) }),
		}),
		TypeText = Body({ AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -22), Size = UDim2.new(1, -10, 0, 14),
			TextSize = 11, TextXAlignment = Enum.TextXAlignment.Center, TextColor3 = accent:Lerp(Color3.new(1, 1, 1), 0.4),
			Text = shortArchetype, ZIndex = 7 }),
		PowerText = inkNumber({ AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -3), Size = UDim2.new(1, -10, 0, 18),
			MaxSize = 15, TextColor3 = gilt, Text = "10K–160K PWR", ZIndex = 7 }),
	})
end

-- A Gem / Gold card.
local function currencyCard(order: number, offer: ShopConfig.Offer, amount: number, icon: string, tone: string, onBuy: (ShopConfig.Offer) -> ())
	local t = Tones[tone]
	return Panel({ LayoutOrder = order, Size = UDim2.fromOffset(196, 236), Radius = 14, Top = t.Top, Bottom = Tones.Deep.Bottom, Rail = t.Rail }, {
		Tag = if offer.Tag then Components.Pill({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 8, 0, -10), Size = UDim2.fromOffset(0, 26), AutomaticSize = Enum.AutomaticSize.X,
			Radius = 13, Top = Tones.Crimson.Top:Lerp(Color3.fromRGB(255, 80, 80), 0.4), Bottom = Tones.Crimson.Bottom, Rail = Tones.Crimson.Rail, ZIndex = 8 }, 10,
			{ AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 26), TextScaled = false, TextSize = 13, Outline = 2, Gold = false, Text = offer.Tag, ZIndex = 9 }) else nil,
		Art = IconAt(icon, 86, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 16), ZIndex = 4 }),
		Amount = inkNumber({ Position = UDim2.fromOffset(8, 108), Size = UDim2.new(1, -16, 0, 34), MaxSize = 30, TextColor3 = if offer.Grant.Kind == "Gems" then Color3.fromRGB(170, 250, 255) else TEXT.Gold,
			Text = Components.Abbreviate(amount), ZIndex = 4 }),
		Label = Body({ Position = UDim2.fromOffset(8, 144), Size = UDim2.new(1, -16, 0, 18), TextSize = 14, TextXAlignment = Enum.TextXAlignment.Center, Text = offer.Label, ZIndex = 4 }),
		Buy = e(PriceButton, { Offer = offer, Tone = "Gold", Position = UDim2.fromOffset(12, 176), Size = UDim2.new(1, -24, 0, 46), OnBuy = onBuy }),
	})
end

local function sectionHeader(order: number, icon: string, title: string, subtitle: string)
	return e("Frame", { LayoutOrder = order, Size = UDim2.new(1, 0, 0, 44), BackgroundTransparency = 1 }, {
		Icon = IconAt(icon, 40, { Position = UDim2.fromOffset(0, 2), ZIndex = 4 }),
		Title = Heavy({ Position = UDim2.fromOffset(50, 0), Size = UDim2.new(1, -50, 0, 26), MaxSize = 22, TextXAlignment = Enum.TextXAlignment.Left, Text = title, ZIndex = 4 }),
		Sub = Body({ Position = UDim2.fromOffset(50, 26), Size = UDim2.new(1, -50, 0, 16), TextSize = 13, TextColor3 = TEXT.Muted, Text = subtitle, ZIndex = 4 }),
	})
end

local function ShopPanel(props: { Profile: any, Width: number, OnClose: () -> () })
	local restricted, setRestricted = React.useState(true) -- hide summon packs until the policy says otherwise
	local status, setStatus = React.useState("")
	local chargingRow, setChargingRow = React.useState(nil :: string?)
	local passOrder = ShopConfig.PassOrder or { "ForgeAutoRoll" }
	local passOwned, setPassOwned = React.useState(function(): { [string]: boolean }
		local map: { [string]: boolean } = {}
		for _, key in passOrder do
			local p = ShopConfig.Passes and ShopConfig.Passes[key]
			if p then map[key] = LocalPlayer:GetAttribute(p.Attribute) == true end
		end
		return map
	end)
	local passPrices, setPassPrices = React.useState(function(): { [string]: number }
		local map: { [string]: number } = {}
		for _, key in passOrder do
			local p = ShopConfig.Passes and ShopConfig.Passes[key]
			if p then map[key] = p.RobuxPrice end
		end
		return map
	end)
	local profileFocus = if props.Profile and type(props.Profile.AnvilSpark) == "table" then props.Profile.AnvilSpark.Focus else nil
	local selectedFocus, setSelectedFocus = React.useState(profileFocus or AnvilBanner.DEFAULT_FOCUS)
	React.useEffect(function()
		if profileFocus then setSelectedFocus(profileFocus) end
	end, { profileFocus })

	React.useEffect(function()
		ContextActionService:BindAction(CLOSE_ACTION, function(_, state)
			if state == Enum.UserInputState.Begin then props.OnClose() end
			return Enum.ContextActionResult.Sink
		end, false, Enum.KeyCode.ButtonB)
		local alive = true
		task.spawn(function()
			local ok, info = pcall(function() return PolicyService:GetPolicyInfoForPlayerAsync(LocalPlayer) end)
			if alive then setRestricted(not ok or (info :: any).ArePaidRandomItemsRestricted == true) end
		end)
		for _, key in passOrder do
			local p = ShopConfig.Passes and ShopConfig.Passes[key]
			if p and p.GamePassId ~= 0 then
				task.spawn(function()
					local live = fetchLivePrice(p.GamePassId, Enum.InfoType.GamePass, p.RobuxPrice)
					if alive then
						setPassPrices(function(prev)
							local nextMap = table.clone(prev)
							nextMap[key] = live
							return nextMap
						end)
					end
				end)
			end
		end
		local conn = MarketplaceService.PromptProductPurchaseFinished:Connect(function(userId, _productId, purchased)
			if userId == LocalPlayer.UserId then
				setChargingRow(nil)
				setStatus(if purchased then "Thank you! Your purchase is on its way." else "Purchase cancelled.")
			end
		end)
		local function syncPasses()
			local nextMap: { [string]: boolean } = {}
			for _, key in passOrder do
				local p = ShopConfig.Passes and ShopConfig.Passes[key]
				if p then nextMap[key] = LocalPlayer:GetAttribute(p.Attribute) == true end
			end
			setPassOwned(nextMap)
		end
		local passAttrConns: { RBXScriptConnection } = {}
		for _, key in passOrder do
			local p = ShopConfig.Passes and ShopConfig.Passes[key]
			if p then
				table.insert(passAttrConns, LocalPlayer:GetAttributeChangedSignal(p.Attribute):Connect(syncPasses))
			end
		end
		local passPurchaseConn = MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, _passId, purchased)
			if player == LocalPlayer then
				setStatus(if purchased then "GamePass unlocked!" else "Purchase closed.")
				syncPasses()
			end
		end)
		syncPasses()
		return function()
			alive = false
			ContextActionService:UnbindAction(CLOSE_ACTION)
			conn:Disconnect()
			for _, c in passAttrConns do c:Disconnect() end
			passPurchaseConn:Disconnect()
		end
	end, {})

	local function buy(offer: ShopConfig.Offer)
		if offer.ProductId == 0 then
			setStatus(offer.Label .. " isn't on sale yet.")
			return
		end
		local banner = offer.Grant and (offer.Grant :: any).Banner
		if banner == "A_STARS_ARRIVAL" then
			setChargingRow("Starfall")
		elseif banner == "GILDED_MIRROR" then
			setChargingRow("Mirror")
		elseif banner == "GILDED_ANVIL" then
			setChargingRow("Anvil")
		else
			setChargingRow(nil)
		end
		setStatus("Opening Roblox checkout…")
		MarketplaceService:PromptProductPurchase(LocalPlayer, offer.ProductId)
	end

	local function claimSpark(heroId: string)
		setStatus("Claiming your Spark…")
		task.spawn(function()
			local remotes = ReplicatedStorage:FindFirstChild("Remotes")
			local progression = remotes and remotes:FindFirstChild("ProgressionRemotes")
			local remote = progression and progression:FindFirstChild("ClaimMirrorSpark")
			if not remote then setStatus("The Spark isn't available right now.") return end
			local ok, result = pcall(function() return (remote :: RemoteFunction):InvokeServer(heroId) end)
			setStatus(if ok and type(result) == "table" and result.Success then "Spark claimed!"
				elseif ok and type(result) == "table" then tostring(result.Message) else "Couldn't claim the Spark. Try again.")
		end)
	end

	local function selectAnvilFocus(focusType: string)
		setSelectedFocus(focusType)
		setStatus("Setting Gilded Anvil Focus…")
		task.spawn(function()
			local remotes = ReplicatedStorage:FindFirstChild("Remotes")
			local progression = remotes and remotes:FindFirstChild("ProgressionRemotes")
			local remote = progression and progression:FindFirstChild("SetAnvilFocus")
			if not remote then setStatus("Focus picker isn't ready right now.") return end
			local ok, result = pcall(function() return (remote :: RemoteFunction):InvokeServer(focusType) end)
			if ok and type(result) == "table" and result.Success then
				setSelectedFocus(result.Focus or focusType)
				setStatus("Focus set to " .. tostring(result.DisplayName or focusType) .. " (40%).")
			else
				setStatus(if ok and type(result) == "table" then tostring(result.Message) else "Couldn't set Focus.")
			end
		end)
	end

	local function claimAnvilSpark(weaponId: string)
		setStatus("Forging your Gilded Anvil Spark…")
		task.spawn(function()
			local remotes = ReplicatedStorage:FindFirstChild("Remotes")
			local progression = remotes and remotes:FindFirstChild("ProgressionRemotes")
			local remote = progression and progression:FindFirstChild("ClaimAnvilSpark")
			if not remote then setStatus("The Spark isn't available right now.") return end
			local ok, result = pcall(function() return (remote :: RemoteFunction):InvokeServer(weaponId) end)
			setStatus(if ok and type(result) == "table" and result.Success then "Gildforged relic claimed!"
				elseif ok and type(result) == "table" then tostring(result.Message) else "Couldn't claim the Spark. Try again.")
		end)
	end

	local narrow = props.Width < 820
	local profile = props.Profile
	local featured = ShopConfig.Featured
	local banner = HeroCatalog.LimitedBanner
	local rows: { [string]: any } = {
		Layout = e("UIListLayout", { Padding = UDim.new(0, 16), SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = Enum.HorizontalAlignment.Center }),
		Pad = e("UIPadding", { PaddingTop = UDim.new(0, 16), PaddingBottom = UDim.new(0, 20), PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 14) }),
	}

	-- Featured LIMITED pack ----------------------------------------------------------------------
	if not restricted then
		local tiles: { [string]: any } = {
			Layout = e("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Bottom,
				HorizontalAlignment = Enum.HorizontalAlignment.Center, Padding = UDim.new(0, 12), SortOrder = Enum.SortOrder.LayoutOrder }),
		}
		local tiers = featured.ShowcaseTiers
		-- Smaller heroes first, the top tier last and largest (like a reveal).
		for i = #tiers, 1, -1 do
			local id = banner.HeroesByStar[tiers[i]]
			if id then tiles["T" .. i] = heroTile(#tiers - i + 1, id, i == 1) end
		end
		local buys: { [string]: any } = {
			Layout = e("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Center,
				Padding = UDim.new(0, 14), SortOrder = Enum.SortOrder.LayoutOrder }),
		}
		for i, offer in featured.Offers do
			buys["O" .. i] = e("Frame", { LayoutOrder = i, Size = UDim2.fromOffset(196, 84), BackgroundTransparency = 1 }, {
				Was = if offer.WasPrice then Body({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -4, 0, -20), Size = UDim2.fromOffset(110, 18), TextSize = 14,
					TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = Color3.fromRGB(255, 140, 140), Text = string.format("<s>%d</s> %s", offer.WasPrice, offer.Tag or ""), ZIndex = 7 }) else nil,
				Button = e(PriceButton, { Offer = offer, Tone = if offer.WasPrice then "Gold" else "Violet", Shine = offer.WasPrice ~= nil, Size = UDim2.new(1, 0, 0, 52), OnBuy = buy }),
				Label = Heavy({ Position = UDim2.fromOffset(0, 56), Size = UDim2.new(1, 0, 0, 22), MaxSize = 16, Outline = 2, Gold = false,
					Text = string.format("%s · %d summon%s", offer.Label, offer.Grant.Amount, if offer.Grant.Amount == 1 then "" else "s"), ZIndex = 7 }),
			})
		end
		local gilt = Color3.fromRGB(212, 175, 90)
		rows.Featured = Panel({ LayoutOrder = 3, Size = UDim2.new(1, 0, 0, 470), Radius = 16,
			Top = Tones.Violet.Top:Lerp(gilt, 0.25), Bottom = Tones.Deep.Bottom, Rail = gilt }, {
			Fx = e(BannerFx.Backdrop, { Color = Color3.fromRGB(56, 189, 248), Accent = gilt, Radius = 16, ZIndex = 4, Variant = "Starfall", Charging = chargingRow == "Starfall" }),
			Crest = IconAt("Spark", 54, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -16, 0, 10), ZIndex = 6 }),
			Title = Heavy({ Position = UDim2.fromOffset(22, 14), Size = UDim2.new(1, -220, 0, 46), MaxSize = 42, TextXAlignment = Enum.TextXAlignment.Left,
				Text = featured.Title, ZIndex = 6 }),
			-- Gold pill with white, ink-outlined text (it was dark red on white under an ink rail).
			Limited = Panel({ Position = UDim2.fromOffset(24, 62), Size = UDim2.fromOffset(104, 26), Radius = 13, Top = Color3.fromRGB(255, 216, 92), Bottom = Color3.fromRGB(222, 136, 28),
				Rail = Color3.fromRGB(255, 250, 214), ZIndex = 6 }, {
				Text = Heavy({ Size = UDim2.fromScale(1, 1), MaxSize = 15, Outline = 2, Gold = false, TextColor3 = Color3.new(1, 1, 1), Text = "LIMITED", ZIndex = 8 }),
			}),
			Sub = Body({ Position = UDim2.fromOffset(140, 66), Size = UDim2.new(1, -160, 0, 18), TextSize = 14, TextColor3 = Color3.fromRGB(203, 213, 225), Text = featured.Subtitle, ZIndex = 6 }),
			Tiles = e("Frame", { Position = UDim2.fromOffset(16, 94), Size = UDim2.new(1, -32, 0, 240), BackgroundTransparency = 1, ZIndex = 5 }, tiles),
			Buys = e("Frame", { Position = UDim2.fromOffset(16, 360), Size = UDim2.new(1, -32, 0, 84), BackgroundTransparency = 1, ZIndex = 5 }, buys),
		})
	end

	-- The Gilded Mirror ---------------------------------------------------------------------------
	if not restricted then
		local mirror = ShopConfig.Mirror
		local mb = HeroCatalog.MirrorBanner
		local tiles: { [string]: any } = {
			Layout = e("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Bottom,
				HorizontalAlignment = Enum.HorizontalAlignment.Center, Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }),
		}
		-- Isabelle first, Rook (featured) last and largest. The odds are listed before purchase (paid random items).
		local odds = {}
		for tier = 7, mb.MaxStar do
			local id = mb.HeroesByStar[tier]
			if id then
				tiles["T" .. tier] = heroTile(tier, id, tier == mb.MaxStar)
				table.insert(odds, HeroCatalog.Seeds[id].DisplayName .. " " .. tostring(math.round(mb.Rates[tier] * 1000) / 10) .. "%")
			end
		end
		local floorHero = HeroCatalog.Seeds[mb.HeroesByStar[mb.TenPullMinTier]].DisplayName
		local oddsText = "Odds: " .. table.concat(odds, " · ") .. ". Every 10x includes " .. floorHero
			.. " or better. Mirror heroes copy 110-150% of your best hero's power."
		local buys: { [string]: any } = {
			Layout = e("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Center,
				Padding = UDim.new(0, 14), SortOrder = Enum.SortOrder.LayoutOrder }),
		}
		for i, offer in mirror.Offers do
			buys["O" .. i] = e("Frame", { LayoutOrder = i, Size = UDim2.fromOffset(196, 84), BackgroundTransparency = 1 }, {
				Was = if offer.WasPrice then Body({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -4, 0, -20), Size = UDim2.fromOffset(110, 18), TextSize = 14,
					TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = Color3.fromRGB(255, 140, 140), Text = string.format("<s>%d</s> %s", offer.WasPrice, offer.Tag or ""), ZIndex = 7 }) else nil,
				Button = e(PriceButton, { Offer = offer, Tone = if offer.WasPrice then "Gold" else "Crimson", Shine = offer.WasPrice ~= nil, Size = UDim2.new(1, 0, 0, 52), OnBuy = buy }),
				Label = Heavy({ Position = UDim2.fromOffset(0, 56), Size = UDim2.new(1, 0, 0, 22), MaxSize = 16, Outline = 2, Gold = false,
					Text = string.format("%s · %d summon%s", offer.Label, offer.Grant.Amount, if offer.Grant.Amount == 1 then "" else "s"), ZIndex = 7 }),
			})
		end

		-- Spark: progress, and a pick button per hero while a pick is banked.
		local spark = profile and profile.MirrorSpark
		local sparkPulls = if spark and type(spark.Pulls) == "number" then spark.Pulls else 0
		local picks = if spark and type(spark.Selections) == "number" then spark.Selections else 0
		local sparkRow: { [string]: any } = {
			Layout = e("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Center,
				VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
			Text = Heavy({ LayoutOrder = 0, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 24), MaxSize = 16, Outline = 2, Gold = picks > 0,
				Text = if picks > 0 then string.format("SPARK READY (%d) · CHOOSE:", picks)
					else string.format("SPARK %d / %d · pick any hero at %d pulls", sparkPulls, mb.SparkPulls, mb.SparkPulls), ZIndex = 7 }),
		}
		if picks > 0 then
			for tier = 7, mb.MaxStar do
				local id = mb.HeroesByStar[tier]
				local seed = id and HeroCatalog.Seeds[id]
				if seed then
					local t = Tones.Crimson
					sparkRow["P" .. tier] = Panel({ Class = "TextButton", Text = "", AutoButtonColor = false, Selectable = true, LayoutOrder = tier,
						Size = UDim2.fromOffset(104, 34), Radius = 10, Top = t.Top, Bottom = t.Bottom, Rail = Theme.RarityColor(seed.Rarity), ZIndex = 7,
						[React.Event.Activated] = function() claimSpark(id) end,
					}, {
						Breathe = e(BannerFx.Breathe, { Amount = 0.06, Period = 1.4 }),
						Name = Heavy({ Size = UDim2.fromScale(1, 1), MaxSize = 15, Outline = 2, Gold = false, Text = seed.DisplayName, ZIndex = 8 }),
					})
				end
			end
		end

		rows.Mirror = Panel({ LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 548), Radius = 16,
			Top = Tones.Crimson.Top:Lerp(Color3.fromRGB(180, 40, 50), 0.35), Bottom = Tones.Crimson.Bottom, Rail = TEXT.Gold }, {
			Fx = e(BannerFx.Backdrop, { Color = Color3.fromRGB(255, 214, 120), Accent = TEXT.Gold, Motes = 20, Radius = 16, ZIndex = 4, Variant = "Mirror", Charging = chargingRow == "Mirror" }),
			Crest = IconAt("Spark", 54, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -16, 0, 10), ZIndex = 6 }),
			Title = Heavy({ Position = UDim2.fromOffset(22, 14), Size = UDim2.new(1, -220, 0, 46), MaxSize = 42, TextXAlignment = Enum.TextXAlignment.Left,
				Text = mirror.Title, ZIndex = 6 }),
			Premium = Panel({ Position = UDim2.fromOffset(24, 62), Size = UDim2.fromOffset(104, 26), Radius = 13, Top = Color3.fromRGB(240, 214, 140), Bottom = Color3.fromRGB(176, 130, 50),
				Rail = Color3.fromRGB(255, 250, 214), ZIndex = 6 }, {
				Text = Heavy({ Size = UDim2.fromScale(1, 1), MaxSize = 15, Outline = 2, Gold = false, TextColor3 = Color3.new(1, 1, 1), Text = "PREMIUM", ZIndex = 8 }),
			}),
			Sub = Body({ Position = UDim2.fromOffset(140, 66), Size = UDim2.new(1, -160, 0, 18), TextSize = 14, TextColor3 = Color3.fromRGB(255, 220, 210), Text = mirror.Subtitle, ZIndex = 6 }),
			Tiles = e("Frame", { Position = UDim2.fromOffset(16, 94), Size = UDim2.new(1, -32, 0, 240), BackgroundTransparency = 1, ZIndex = 5 }, tiles),
			Odds = Body({ Position = UDim2.fromOffset(16, 342), Size = UDim2.new(1, -32, 0, 36), TextSize = 13, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Center,
				TextColor3 = Color3.fromRGB(255, 220, 210), Text = oddsText, ZIndex = 6 }),
			Buys = e("Frame", { Position = UDim2.fromOffset(16, 400), Size = UDim2.new(1, -32, 0, 84), BackgroundTransparency = 1, ZIndex = 5 }, buys),
			Spark = e("Frame", { Position = UDim2.fromOffset(16, 498), Size = UDim2.new(1, -32, 0, 36), BackgroundTransparency = 1, ZIndex = 5 }, sparkRow),
		})
	end

	-- The Gilded Anvil (Tier-8 Gildforged artifacts) -----------------------------------------------
	if not restricted then
		local anvilShop = ShopConfig.Anvil
		local ab = ArtifactCatalog.AnvilBanner
		local activeFocusType = AnvilBanner.ResolveFocusType(selectedFocus) or AnvilBanner.DEFAULT_FOCUS
		local activeFocusWeapon = AnvilBanner.ResolveWeaponId(activeFocusType)
		local tiles: { [string]: any } = {
			Layout = e("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center,
				HorizontalAlignment = Enum.HorizontalAlignment.Center, Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder, Wraps = narrow }),
		}
		for i, weaponId in ab.Weapons do
			tiles["W" .. i] = e(AnvilWeaponTile, {
				Order = i, WeaponId = weaponId, Focused = weaponId == activeFocusWeapon, OnSelectFocus = selectAnvilFocus,
			})
		end

		local focusSeed = activeFocusWeapon and ArtifactCatalog.Seeds[activeFocusWeapon]
		local oddsText = string.format(
			"Focus: %s (40%%) · Other five: 12%% each · Every 10x guarantees your Focus · 10,000 Power (1★) to 160,000 (7★) · Counts toward inventory cap · Sells for Tier-8 Gold.",
			if focusSeed then focusSeed.DisplayName else activeFocusType
		)

		local buys: { [string]: any } = {
			Layout = e("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Center,
				Padding = UDim.new(0, 14), SortOrder = Enum.SortOrder.LayoutOrder }),
		}
		for i, offer in anvilShop.Offers do
			buys["O" .. i] = e("Frame", { LayoutOrder = i, Size = UDim2.fromOffset(196, 84), BackgroundTransparency = 1 }, {
				Was = if offer.WasPrice then Body({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -4, 0, -20), Size = UDim2.fromOffset(110, 18), TextSize = 14,
					TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = Color3.fromRGB(255, 224, 140), Text = string.format("<s>%d</s> %s", offer.WasPrice, offer.Tag or ""), ZIndex = 7 }) else nil,
				Button = e(PriceButton, { Offer = offer, Tone = "Gold", Shine = offer.WasPrice ~= nil, Size = UDim2.new(1, 0, 0, 52), OnBuy = buy }),
				Label = Heavy({ Position = UDim2.fromOffset(0, 56), Size = UDim2.new(1, 0, 0, 22), MaxSize = 16, Outline = 2, Gold = false,
					Text = string.format("%s · %d forge%s", offer.Label, offer.Grant.Amount, if offer.Grant.Amount == 1 then "" else "s"), ZIndex = 7 }),
			})
		end

		local anvilSpark = profile and profile.AnvilSpark
		local sparkPulls = if anvilSpark and type(anvilSpark.Pulls) == "number" then anvilSpark.Pulls else 0
		local picks = if anvilSpark and type(anvilSpark.Selections) == "number" then anvilSpark.Selections else 0
		local sparkRow: { [string]: any } = {
			Layout = e("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Center,
				VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Wraps = true }),
			Text = Heavy({ LayoutOrder = 0, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 24), MaxSize = 15, Outline = 2, Gold = picks > 0,
				Text = if picks > 0 then string.format("SPARK READY (%d) · FORGE:", picks)
					else string.format("SPARK %d / %d · pick any relic at %d pulls", sparkPulls, ab.SparkPulls, ab.SparkPulls), ZIndex = 7 }),
		}
		if picks > 0 then
			for i, weaponId in ab.Weapons do
				local seed = ArtifactCatalog.Seeds[weaponId]
				if seed then
					local shortLabel = string.match(seed.DisplayName, "^(%S+)") or seed.DisplayName
					local vfxColor = WeaponVfxConfig.GetProfile(weaponId, 8).Color
					sparkRow["S" .. i] = Panel({ Class = "TextButton", Text = "", AutoButtonColor = false, Selectable = true, LayoutOrder = i,
						Size = UDim2.fromOffset(100, 32), Radius = 10, Top = Tones.Gold.Top, Bottom = Tones.Gold.Bottom, Rail = vfxColor, ZIndex = 7,
						[React.Event.Activated] = function() claimAnvilSpark(weaponId) end,
					}, {
						Breathe = e(BannerFx.Breathe, { Amount = 0.06, Period = 1.4 }),
						Name = Heavy({ Size = UDim2.fromScale(1, 1), MaxSize = 14, Outline = 2, Gold = false, Text = shortLabel, ZIndex = 8 }),
					})
				end
			end
		end

		local anvilGold = Color3.fromRGB(240, 186, 68)
		rows.Anvil = Panel({ LayoutOrder = 2, Size = UDim2.new(1, 0, 0, if narrow then 680 else 538), Radius = 16,
			Top = Tones.Deep.Top:Lerp(Color3.fromRGB(168, 108, 28), 0.45), Bottom = Tones.Deep.Bottom, Rail = anvilGold }, {
			Fx = e(BannerFx.Backdrop, { Color = Color3.fromRGB(255, 224, 128), Accent = Color3.fromRGB(255, 248, 212), Motes = 22, Radius = 16, ZIndex = 4, Variant = "Anvil", Charging = chargingRow == "Anvil" }),
			Crest = IconAt("Forge", 54, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -16, 0, 10), ZIndex = 6 }),
			Title = Heavy({ Position = UDim2.fromOffset(22, 14), Size = UDim2.new(1, -220, 0, 46), MaxSize = 42, TextXAlignment = Enum.TextXAlignment.Left,
				Text = anvilShop.Title, ZIndex = 6 }),
			Tag = Panel({ Position = UDim2.fromOffset(24, 62), Size = UDim2.fromOffset(118, 26), Radius = 13, Top = Color3.fromRGB(255, 224, 118), Bottom = Color3.fromRGB(196, 128, 28),
				Rail = Color3.fromRGB(255, 250, 214), ZIndex = 6 }, {
				Text = Heavy({ Size = UDim2.fromScale(1, 1), MaxSize = 14, Outline = 2, Gold = false, TextColor3 = INK, Text = "GILDFORGED", ZIndex = 8 }),
			}),
			Sub = Body({ Position = UDim2.fromOffset(152, 66), Size = UDim2.new(1, -172, 0, 18), TextSize = 14, TextColor3 = Color3.fromRGB(255, 236, 196),
				Text = anvilShop.Subtitle .. " · Tap a tile to change Focus", ZIndex = 6 }),
			Tiles = e("Frame", { Position = UDim2.fromOffset(14, 96), Size = UDim2.new(1, -28, 0, if narrow then 420 else 218), BackgroundTransparency = 1, ZIndex = 5 }, tiles),
			Odds = Body({ AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 16, 1, -148), Size = UDim2.new(1, -32, 0, 36), TextSize = 13, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Center,
				TextColor3 = Color3.fromRGB(255, 236, 196), Text = oddsText, ZIndex = 6 }),
			Buys = e("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 16, 1, -56), Size = UDim2.new(1, -32, 0, 84), BackgroundTransparency = 1, ZIndex = 5 }, buys),
			Spark = e("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 16, 1, -12), Size = UDim2.new(1, -32, 0, 38), BackgroundTransparency = 1, ZIndex = 5 }, sparkRow),
		})
	end

	-- Gems ------------------------------------------------------------------------------------------
	local function cardRow(order: number, list: { ShopConfig.Offer }, icon: string, tone: string)
		local kids: { [string]: any } = {
			Layout = e("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Center,
				Padding = UDim.new(0, 14), SortOrder = Enum.SortOrder.LayoutOrder, Wraps = true }),
		}
		for i, offer in list do
			-- Gold packs follow the Master's frontier floor (ShopConfig.GrantAmount), the same number the server grants.
			kids["C" .. i] = currencyCard(i, offer, ShopConfig.GrantAmount(offer, profile and profile.HighestClearedFloor), icon, tone, buy)
		end
		return e("Frame", { LayoutOrder = order, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1 }, kids)
	end
	rows.GemsHeader = sectionHeader(4, "Gems", "GEMS", "Summon heroes and artifacts")
	rows.Gems = cardRow(5, ShopConfig.Gems, "Gems", "Teal")
	rows.GoldHeader = sectionHeader(6, "Gold", "GOLD", "Unlock upgrades and promote heroes")
	rows.Gold = cardRow(7, ShopConfig.Gold, "Gold", "Bronze")

	-- Permanent GamePasses (Forge Auto-Roll, Reforge Auto-Roll)
	do
		local passCards: { [string]: any } = {
			Layout = e("UIListLayout", { FillDirection = Enum.FillDirection.Vertical, Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }),
		}
		local passCount = 0
		for idx, key in passOrder do
			local pass = ShopConfig.Passes and ShopConfig.Passes[key]
			if not pass then continue end
			passCount += 1
			local ownsPass = passOwned[key] == true
			local livePass = pass.GamePassId ~= 0
			local price = passPrices[key] or pass.RobuxPrice
			local t = Tones[if ownsPass then "Jade" elseif livePass then "Gold" else "Slate"]
			local isReforge = key == "ReforgeAutoRoll"
			local tint = if isReforge then Color3.fromRGB(142, 68, 173) else Color3.fromRGB(249, 115, 22)
			local iconName = if isReforge then "Hammer" else "Forge"
			passCards["Pass_" .. key] = Panel({
				LayoutOrder = idx, Size = UDim2.new(1, 0, 0, 96), Radius = 14,
				Top = Tones.Deep.Top:Lerp(tint, 0.28), Bottom = Tones.Deep.Bottom, Rail = Color3.fromRGB(251, 191, 36),
			}, {
				Icon = IconAt(iconName, 52, { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 18, 0.5, 0), ZIndex = 6 }),
				Label = Heavy({ Position = UDim2.fromOffset(82, 18), Size = UDim2.new(1, -280, 0, 28), MaxSize = 24,
					TextXAlignment = Enum.TextXAlignment.Left, Text = pass.Label, ZIndex = 6 }),
				Desc = Body({ Position = UDim2.fromOffset(82, 48), Size = UDim2.new(1, -280, 0, 32), TextSize = 14, TextWrapped = true,
					TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = TEXT.Parchment, Text = pass.Subtitle, ZIndex = 6 }),
				BuyBtn = Panel({
					Class = "TextButton", Text = "", AutoButtonColor = false, Selectable = not ownsPass,
					AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -18, 0.5, 0), Size = UDim2.fromOffset(172, 52),
					Radius = 12, Top = t.Top, Bottom = t.Bottom, Rail = t.Rail, ZIndex = 6,
					[React.Event.Activated] = function()
						if ownsPass then return end
						if not livePass then
							setStatus(pass.Label .. " is coming soon.")
							return
						end
						setStatus("Confirm your GamePass purchase in the Roblox prompt…")
						pcall(function()
							MarketplaceService:PromptGamePassPurchase(LocalPlayer, pass.GamePassId)
						end)
					end,
				}, {
					Row = e("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 7 }, {
						Layout = e("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Center,
							VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
						Mark = if ownsPass then nil elseif livePass then IconAt("Robux", 24, { LayoutOrder = 1, ZIndex = 8 }) else IconAt("Lock", 20, { LayoutOrder = 1, ZIndex = 8 }),
						Text = Heavy({ LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 26), MaxSize = if ownsPass or livePass then 19 else 14,
							Outline = 2, Gold = false, TextColor3 = if ownsPass then Color3.new(1, 1, 1) elseif livePass then Color3.new(1, 1, 1) else Color3.fromRGB(148, 163, 184),
							Text = if ownsPass then "OWNED" elseif livePass then tostring(price) else "COMING SOON", ZIndex = 8 }),
					}),
				}),
			})
		end
		if passCount > 0 then
			rows.PassesHeader = sectionHeader(8, "Forge", "GAMEPASSES", "Permanent account conveniences")
			rows.Passes = e("Frame", {
				LayoutOrder = 9, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
			}, passCards)
		end
	end

	local gems = profile and profile.Currencies and profile.Currencies.Gems or 0
	local gold = profile and profile.Currencies and profile.Currencies.Gold or 0

	return e("Frame", {
		Name = "ShopOverlay", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 20,
	}, {
		Scrim = e("TextButton", {
			Name = "Scrim", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(6, 10, 16), BackgroundTransparency = 1, Text = "", AutoButtonColor = false, Selectable = false, ZIndex = 20,
			[React.Event.Activated] = function() props.OnClose() end,
		}),
		Window = Panel({
			Class = "TextButton", Text = "", AutoButtonColor = false, Selectable = false, Active = true, -- swallows clicks so they don't reach the scrim
			ref = function(rbx: Instance?) if rbx then rbx:SetAttribute("NoFeel", true) end end,
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(1, -24, 1, -24), Radius = 16, ZIndex = 21,
		}, {
			Max = e("UISizeConstraint", { MaxSize = Vector2.new(1040, 760) }),
			Pop = e(WindowScale, { Window = "Index" }),
			Icon = IconAt("Shop", 66, { Position = UDim2.fromOffset(16, -14), ZIndex = 26 }),
			Title = Heavy({ AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 10), Size = UDim2.fromOffset(300, 48), MaxSize = 44, Text = "STORE", ZIndex = 25 }),
			Wallet = e("Frame", { Position = UDim2.fromOffset(92, 18), Size = UDim2.fromOffset(260, 32), BackgroundTransparency = 1, ZIndex = 25, Visible = not narrow }, {
				Layout = e("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
				GemIcon = IconAt("Gems", 26, { LayoutOrder = 1, ZIndex = 26 }),
				Gems = inkNumber({ LayoutOrder = 2, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 26), TextScaled = false, TextSize = 18,
					TextColor3 = Color3.fromRGB(170, 250, 255), Text = Components.Abbreviate(gems) .. "  ", ZIndex = 26 }),
				GoldIcon = IconAt("Gold", 26, { LayoutOrder = 3, ZIndex = 26 }),
				Gold = inkNumber({ LayoutOrder = 4, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 26), TextScaled = false, TextSize = 18,
					TextColor3 = TEXT.Gold, Text = Components.Abbreviate(gold), ZIndex = 26 }),
			}),
			Close = Panel({
				Class = "TextButton", Text = "", AutoButtonColor = false, Selectable = true, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -18, 0, 14),
				Size = UDim2.fromOffset(48, 44), Radius = 10, Top = Tones.Crimson.Top, Bottom = Tones.Crimson.Bottom, Rail = Tones.Crimson.Rail, ZIndex = 25,
				[React.Event.Activated] = function() props.OnClose() end,
			}, {
				X = IconAt("Close", 20, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), ZIndex = 27 }),
			}),
			Scroll = e("ScrollingFrame", {
				Position = UDim2.fromOffset(16, 70), Size = UDim2.new(1, -32, 1, -112), BackgroundTransparency = 1, BorderSizePixel = 0,
				ScrollBarThickness = 6, ScrollBarImageColor3 = Color3.fromRGB(240, 196, 110), AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), ZIndex = 22,
			}, rows),
			Status = Body({ AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -12), Size = UDim2.new(1, -40, 0, 20), TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Center, TextColor3 = TEXT.Muted, Text = status, ZIndex = 25 }),
		}),
	})
end

return ShopPanel
