--!strict
-- ServerScriptService/Core/ShopService.server.luau
-- Robux Store purchases (Developer Products, ShopConfig). MarketplaceService.ProcessReceipt is the
-- only place a purchase is granted, and it is idempotent:
--   1. The player must be in this server with a loaded profile, or we answer NotProcessedYet and
--      Roblox retries later (the player is charged only once a receipt is granted).
--   2. The receipt's PurchaseId is recorded in the profile itself (profile.PurchaseIds) in the same
--      step as the grant. A PurchaseId already there was granted before and is not granted again.
--   3. The profile is saved, and only a successful save answers PurchaseGranted. The grant and its
--      PurchaseId are written together, so they are saved together or lost together: if the save
--      fails or the server dies first, Roblox retries the receipt and it is granted exactly once.
-- Summon packs are paid random items: restricted players get Gems instead (ShopConfig.SafeGrant).

local MarketplaceService = game:GetService("MarketplaceService")
local PolicyService = game:GetService("PolicyService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ShopConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("ShopConfig"))
local AnvilBanner = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"):WaitForChild("AnvilBanner"))
local MirrorBanner = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"):WaitForChild("MirrorBanner"))
local InventoryCapacity = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"):WaitForChild("InventoryCapacity"))
local DiscoveryRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"):WaitForChild("DiscoveryRules"))

--============================================================================
-- PERMANENT GAMEPASSES (e.g. Forge Auto-Roll)
--============================================================================
local PASS_CHECK_RETRY_DELAYS = { 1, 2, 4 }

local function grantPass(player: Player, pass: ShopConfig.PassOffer, notify: boolean)
	if player.Parent ~= Players then
		return
	end
	local alreadyOwned = player:GetAttribute(pass.Attribute) == true
	player:SetAttribute(pass.Attribute, true)
	if notify and not alreadyOwned then
		local dm = _G.DataManager
		if dm and dm.SendToast then
			dm.SendToast(player, pass.Label .. " unlocked!", "SUCCESS")
		end
		if dm and dm.FirePremiumPackReveal then
			dm.FirePremiumPackReveal(player, {
				OfferId = pass.Id,
				PackKind = "TREASURY",
				CurrencyKind = if pass.Id == "pass_forge_autoroll" then "ForgeAutoRoll" else pass.Id,
				Label = pass.Label,
				SubLabel = "PERMANENT " .. string.upper(pass.Label) .. " UNLOCKED",
			})
		end
	end
end

-- One pass. Each is checked in its own thread, so a slow or retrying ownership call no longer
-- holds up the passes after it.
local function verifyPass(player: Player, pass: any)
	if player.Parent ~= Players then
		return
	end
	if player:GetAttribute(pass.Attribute) == true then
		return
	end

	local owns = false
	if RunService:IsStudio() then
		local studioAttr = if pass.Id == "pass_reforge_autoroll" then "StudioGrantReforgeAutoRoll" else "StudioGrantAutoRoll"
		owns = workspace:GetAttribute(studioAttr) == true
			or player:GetAttribute(studioAttr) == true
	end

	if not owns and pass.GamePassId ~= 0 then
		local lastErr: any = nil
		for attempt = 1, #PASS_CHECK_RETRY_DELAYS + 1 do
			if player.Parent ~= Players then
				return
			end
			local ok, res = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, pass.GamePassId)
			end)
			if ok then
				owns = res == true
				lastErr = nil
				break
			end
			lastErr = res
			local delaySec = PASS_CHECK_RETRY_DELAYS[attempt]
			if delaySec then
				task.wait(delaySec)
			end
		end
		if lastErr ~= nil then
			warn(string.format("[ShopService] UserOwnsGamePassAsync failed for %s (%d): %s", player.Name, pass.GamePassId, tostring(lastErr)))
		end
	end

	if owns then
		grantPass(player, pass, false)
	end
end

local function verifyPlayerPasses(player: Player)
	for _, pass in pairs(ShopConfig.Passes) do
		task.spawn(verifyPass, player, pass)
	end
end

Players.PlayerAdded:Connect(function(player)
	task.spawn(verifyPlayerPasses, player)
	if RunService:IsStudio() then
		for _, studioAttr in { "StudioGrantAutoRoll", "StudioGrantReforgeAutoRoll" } do
			player:GetAttributeChangedSignal(studioAttr):Connect(function()
				verifyPlayerPasses(player)
			end)
		end
	end
end)
for _, p in ipairs(Players:GetPlayers()) do
	task.spawn(verifyPlayerPasses, p)
end
if RunService:IsStudio() then
	for _, studioAttr in { "StudioGrantAutoRoll", "StudioGrantReforgeAutoRoll" } do
		workspace:GetAttributeChangedSignal(studioAttr):Connect(function()
			for _, p in ipairs(Players:GetPlayers()) do
				verifyPlayerPasses(p)
			end
		end)
	end
end

MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, gamePassId: number, wasPurchased: boolean)
	if not player or player.Parent ~= Players then
		return
	end
	for _, pass in pairs(ShopConfig.Passes) do
		if pass.GamePassId ~= 0 and pass.GamePassId == gamePassId then
			if wasPurchased then
				-- Server-side PromptGamePassPurchaseFinished(wasPurchased = true) is authoritative;
				-- UserOwnsGamePassAsync caches false for the session after the join check.
				grantPass(player, pass, true)
			elseif player:GetAttribute(pass.Attribute) ~= true then
				task.spawn(verifyPlayerPasses, player)
			end
		end
	end
end)

-- Roblox only retries a receipt that is still pending, so the last few PurchaseIds are enough.
local MAX_PURCHASE_IDS = 100
-- PurchaseIds whose grant is running right now.
local inFlight: { [string]: boolean } = {}

local function dataManager(): any
	return _G.DataManager
end

-- Cached per player; a failed lookup counts as restricted (the safe answer).
local restrictedCache: { [Player]: boolean } = {}
local function paidRandomRestricted(player: Player): boolean
	if RunService:IsStudio() and workspace:GetAttribute("StudioAllowPaidRandom") == true then
		return false
	end
	local cached = restrictedCache[player]
	if cached ~= nil then return cached end
	local ok, info = pcall(function()
		return PolicyService:GetPolicyInfoForPlayerAsync(player)
	end)
	local restricted = not ok or (info :: any).ArePaidRandomItemsRestricted == true
	restrictedCache[player] = restricted
	return restricted
end
Players.PlayerRemoving:Connect(function(player)
	restrictedCache[player] = nil
end)

-- Applies one grant to the loaded profile. Returns (toast line, suppressToast).
local function grant(player: Player, offer: ShopConfig.Offer): (string, boolean?)
	local dm = dataManager()
	local profile = dm.GetProfile(player)
	assert(profile, "profile not loaded")
	-- PolicyService lookup may yield; re-verify the player and profile are still active afterward.
	local restricted = paidRandomRestricted(player)
	assert(player.Parent == Players and dm.GetProfile(player) == profile, "player left during policy check")
	local g = ShopConfig.SafeGrant(offer.Grant, restricted)
	if g.Kind == "Gems" then
		-- Gem packs scale with the buyer's frontier patrol income when the receipt is granted (ShopConfig.GrantAmount);
		-- restricted summon packs convert at their fixed Gem rate.
		local amount = if offer.Grant.Kind == "Gems" then ShopConfig.GrantAmount(offer, profile.HighestClearedFloor) else g.Amount
		profile.Currencies.Gems += amount
		dm.SyncProfile(player)
		if dm.FirePremiumPackReveal then
			dm.FirePremiumPackReveal(player, {
				OfferId = offer.Id,
				PackKind = "TREASURY",
				CurrencyKind = "Gems",
				CurrencyAmount = amount,
				Label = offer.Label,
				SubLabel = string.format("+%d Gems", amount),
			})
		end
		return string.format("Purchase complete: +%d Gems!", amount), false
	elseif g.Kind == "Gold" then
		-- Gold packs scale with the buyer's frontier patrol income at the moment the receipt is granted.
		local amount = ShopConfig.GrantAmount(offer, profile.HighestClearedFloor)
		profile.Currencies.Gold += amount
		dm.SyncProfile(player)
		if dm.FirePremiumPackReveal then
			dm.FirePremiumPackReveal(player, {
				OfferId = offer.Id,
				PackKind = "TREASURY",
				CurrencyKind = "Gold",
				CurrencyAmount = amount,
				Label = offer.Label,
				SubLabel = string.format("+%d Gold", amount),
			})
		end
		return string.format("Purchase complete: +%d Gold!", amount), false
	elseif g.Kind == "BattlePass" then
		local message = dm.UnlockPremiumPass(player)
		dm.SyncProfile(player)
		if dm.FirePremiumPackReveal then
			dm.FirePremiumPackReveal(player, {
				OfferId = offer.Id,
				PackKind = "TREASURY",
				CurrencyKind = "BattlePass",
				Label = offer.Label or "Premium Battle Pass",
				SubLabel = "ROYAL BATTLE PASS UNLOCKED",
			})
		end
		return message, false
	else
		if AnvilBanner.IsBanner(g.Banner) then
			local summoned, ok, err = dm.RollAnvilSummons(player, g.Amount, true)
			assert(ok, err or "Gilded Anvil roll failed")
			local newUUIDs = DiscoveryRules.Record(profile, "Artifacts", summoned)
			local focusType = if type(profile.AnvilSpark) == "table" then profile.AnvilSpark.Focus else AnvilBanner.DEFAULT_FOCUS
			dm.SyncProfile(player)
			if dm.FirePremiumPackReveal then
				dm.FirePremiumPackReveal(player, {
					OfferId = offer.Id,
					PackKind = "GILDED_ANVIL",
					BannerId = "GILDED_ANVIL",
					Label = offer.Label or "The Gilded Anvil",
					Items = summoned,
					NewUUIDs = newUUIDs,
					FocusType = focusType,
				})
				return "", true
			end
			local names = {}
			for _, art in summoned do
				table.insert(names, art.DisplayName)
			end
			return "Pack opened: " .. table.concat(names, ", "), false
		end
		local bannerId = g.Banner or "A_STARS_ARRIVAL"
		local summoned = dm.RollSummons(player, bannerId, g.Amount)
		local newUUIDs = DiscoveryRules.Record(profile, "Heroes", summoned)
		dm.SyncProfile(player)
		if dm.FirePremiumPackReveal then
			local packKind = if MirrorBanner.IsBanner(bannerId) then "GILDED_MIRROR" else "STAR_PACK"
			dm.FirePremiumPackReveal(player, {
				OfferId = offer.Id,
				PackKind = packKind,
				BannerId = bannerId,
				Label = offer.Label or (if packKind == "GILDED_MIRROR" then "The Gilded Mirror" else "Star's Arrival Pack"),
				Items = summoned,
				NewUUIDs = newUUIDs,
			})
			return "", true
		end
		local names = {}
		for _, hero in summoned do
			table.insert(names, string.format("%s %d★", hero.DisplayName, hero.Stars or 1))
		end
		return "Pack opened: " .. table.concat(names, ", "), false
	end
end

if RunService:IsStudio() then
	workspace:GetAttributeChangedSignal("StudioTriggerShopOffer"):Connect(function()
		local offerId = workspace:GetAttribute("StudioTriggerShopOffer")
		if type(offerId) ~= "string" or offerId == "" then
			return
		end
		local offer = ShopConfig.ById(offerId)
		if not offer then
			warn("[ShopService] Unknown StudioTriggerShopOffer: " .. tostring(offerId))
			return
		end
		for _, p in ipairs(Players:GetPlayers()) do
			local ok, msg, suppress = pcall(grant, p, offer)
			if not ok then
				warn("[ShopService] StudioTriggerShopOffer failed: " .. tostring(msg))
			elseif not suppress and type(msg) == "string" and msg ~= "" then
				local dm = dataManager()
				if dm and dm.SendToast then
					dm.SendToast(p, msg, "SUCCESS")
				end
			end
		end
	end)
end

MarketplaceService.ProcessReceipt = function(receipt: any): Enum.ProductPurchaseDecision
	local offer = ShopConfig.ByProductId(receipt.ProductId)
	if not offer then
		warn("[ShopService] Unknown ProductId " .. tostring(receipt.ProductId))
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local player = Players:GetPlayerByUserId(receipt.PlayerId)
	local dm = dataManager()
	if not player or not dm or not dm.GetProfile(player) then
		return Enum.ProductPurchaseDecision.NotProcessedYet -- retried when they're back
	end

	local profile = dm.GetProfile(player)
	if type(profile.PurchaseIds) ~= "table" then profile.PurchaseIds = {} end
	local purchaseIds: { string } = profile.PurchaseIds
	local purchaseId = tostring(receipt.PurchaseId)

	-- grant can yield (the PolicyService lookup), so a retry of the same receipt arriving meanwhile
	-- is turned away rather than granted a second time.
	if inFlight[purchaseId] then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local newlyGranted = false
	local robuxSpent = if type(receipt.CurrencySpent) == "number" and receipt.CurrencySpent > 0
		then receipt.CurrencySpent
		else (offer.RobuxPrice or 0)
	if not table.find(purchaseIds, purchaseId) then
		inFlight[purchaseId] = true
		local ok, result, suppressToast = pcall(grant, player, offer)
		inFlight[purchaseId] = nil
		if not ok then
			warn("[ShopService] Grant failed: " .. tostring(result))
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		table.insert(purchaseIds, purchaseId)
		while #purchaseIds > MAX_PURCHASE_IDS do
			table.remove(purchaseIds, 1)
		end
		if robuxSpent > 0 then
			profile.TotalRobuxDonated = (if type(profile.TotalRobuxDonated) == "number" then profile.TotalRobuxDonated else 0) + robuxSpent
		end
		newlyGranted = true
		if not suppressToast and type(result) == "string" and result ~= "" then
			dm.SendToast(player, result, "SUCCESS")
		end
	end

	-- Studio without API access saves nothing, so there is nothing to wait for.
	if not dm.IsPersistent(player) then
		if newlyGranted and robuxSpent > 0 and (_G :: any).DonatedLeaderboard and (_G :: any).DonatedLeaderboard.AddDonated then
			(_G :: any).DonatedLeaderboard.AddDonated(player.UserId, robuxSpent)
		end
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	-- Confirm only once the grant is saved. On failure the grant stays in this session and Roblox
	-- retries the receipt; the PurchaseId above stops it being granted twice.
	if dm.SaveProfile(player) then
		if robuxSpent > 0 and (_G :: any).DonatedLeaderboard and (_G :: any).DonatedLeaderboard.SyncFromProfile then
			(_G :: any).DonatedLeaderboard.SyncFromProfile(player.UserId, profile.TotalRobuxDonated or robuxSpent)
		end
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	return Enum.ProductPurchaseDecision.NotProcessedYet
end
