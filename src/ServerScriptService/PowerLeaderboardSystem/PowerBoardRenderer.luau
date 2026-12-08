--!strict
local Config           = require(script.Parent:WaitForChild("PowerConfig"))
local Utils            = require(script.Parent:WaitForChild("PowerUtils"))
local DataStoreModule  = require(script.Parent:WaitForChild("PowerDataStore"))
local StandBuilder     = require(script.Parent:WaitForChild("PowerStandBuilder"))
local BaseOverhaul     = script.Parent.Parent:WaitForChild("BaseOverhaul")
local RenderHelper     = require(BaseOverhaul:WaitForChild("LeaderboardRenderHelper"))

local Renderer = {}

local refreshNow: (() -> ())? = nil

local function getAllScreenParts(): { BasePart }
	return RenderHelper.ResolveScreenParts("AvxsedPowerWS", "ScreenPower")
end

-- Redraws the board from the last fetched page plus live values (no store access).
local function render()
	local top = DataStoreModule.GetSortedTop(Config.MAX_BOARD_ROWS)

	local ids = table.create(#top)
	local entries: { RenderHelper.CardEntry } = table.create(#top)
	for i, e in ipairs(top) do
		ids[i] = e.UserId
		entries[i] = { UserId = e.UserId, Value = e.Power }
	end
	Utils.resolveNamesBulk(ids)

	local screenParts = getAllScreenParts()
	RenderHelper.RenderScreenCards(
		screenParts,
		entries,
		"TotalPowerLabelFrame",
		"TotalPowerLabel",
		Utils.getUsernamePair,
		Utils.getAvatarThumb,
		Utils.formatPower
	)

	local hasRigstand = false
	for _, s in ipairs(screenParts) do
		if s.Parent and s.Parent:FindFirstChild("Rigstand") then
			hasRigstand = true
			break
		end
	end
	if hasRigstand then
		local top3 = { top[1], top[2], top[3] }
		StandBuilder.Update(top3)
	end
end

-- One scheduled refresh: read the store's top page once, then redraw. Returns whether the read worked.
local function refresh(): boolean
	local fetched = DataStoreModule.FetchTop(Config.MAX_BOARD_ROWS)
	render()
	return fetched
end

-- Admin refresh: re-reads the store now and restarts the shared countdown.
function Renderer.FullRender()
	if refreshNow then
		refreshNow()
	end
end

function Renderer.Tick(secsLeft: number, lastUpdateEpoch: number?)
	local screenParts = getAllScreenParts()
	RenderHelper.TickFooter(screenParts, secsLeft, lastUpdateEpoch)

	for _, screenPart in ipairs(screenParts) do
		local surfaceGui = screenPart:FindFirstChild("SurfaceGui")
		local holder = surfaceGui and surfaceGui:FindFirstChild("Holder")
		local body = holder and holder:FindFirstChild("Body")
		local scrollFrame = body and body:FindFirstChild("ScrollingFrame") :: ScrollingFrame?
		if scrollFrame then
			for _, child in ipairs(scrollFrame:GetChildren()) do
				if child:IsA("Frame") and child.Name:sub(1, 5) == "Card_" then
					local uid = tonumber(child.Name:sub(6))
					if uid and DataStoreModule.IsTracked(uid) then
						local powerFrame = child:FindFirstChild("TotalPowerLabelFrame") or child:FindFirstChild("TotalPlaytimeLabelFrame")
						local powerLbl   = powerFrame and (powerFrame:FindFirstChild("TotalPowerLabel") or powerFrame:FindFirstChild("TotalPlaytimeLabel")) :: TextLabel?
						if powerLbl then
							powerLbl.Text = Utils.formatPower(DataStoreModule.GetPower(uid))
						end
					end
				end
			end
		end
	end
end

-- Ranks re-sort on the shared 5-minute cadence (LeaderboardRules.REFRESH_INTERVAL); in between,
-- Tick keeps the numbers of online players live. Power changes no longer trigger a redraw or a read.
function Renderer.Start()
	refreshNow = RenderHelper.StartSchedule("Power", refresh, Renderer.Tick)
end

return Renderer
