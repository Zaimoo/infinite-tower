--!strict
local Config           = require(script.Parent:WaitForChild("DonatedConfig"))
local Utils            = require(script.Parent:WaitForChild("DonatedUtils"))
local DataStoreModule  = require(script.Parent:WaitForChild("DonatedDataStore"))
local BaseOverhaul     = script.Parent.Parent:WaitForChild("BaseOverhaul")
local RenderHelper     = require(BaseOverhaul:WaitForChild("LeaderboardRenderHelper"))

local Renderer = {}

local refreshNow: (() -> ())? = nil
local renderQueued = false

local function getAllScreenParts(): { BasePart }
	return RenderHelper.ResolveScreenParts("AvxsedDonatedWS", "ScreenDonated")
end

-- Redraws the board from the last fetched page plus live values (no store access).
local function render()
	local top = DataStoreModule.GetSortedTop(Config.MAX_BOARD_ROWS)

	local ids = table.create(#top)
	local entries: { RenderHelper.CardEntry } = table.create(#top)
	for i, e in ipairs(top) do
		ids[i] = e.UserId
		entries[i] = { UserId = e.UserId, Value = e.Donated }
	end
	Utils.resolveNamesBulk(ids)

	local screenParts = getAllScreenParts()
	RenderHelper.RenderScreenCards(
		screenParts,
		entries,
		"TotalDonatedLabelFrame",
		"TotalDonatedLabel",
		Utils.getUsernamePair,
		Utils.getAvatarThumb,
		Utils.formatRobux
	)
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

-- A purchase redraws at once so the donor sees it, from the cached page and live totals only
-- (no store read); the store is still read only on the shared 5-minute cadence.
function Renderer.QueueRender()
	if renderQueued then return end
	renderQueued = true
	task.delay(0.5, function()
		renderQueued = false
		render()
	end)
end

function Renderer.Tick(secsLeft: number, lastUpdateEpoch: number?)
	RenderHelper.TickFooter(getAllScreenParts(), secsLeft, lastUpdateEpoch)
end

function Renderer.Start()
	DataStoreModule.SetOnChangedCallback(function(_uid, _amt)
		Renderer.QueueRender()
	end)
	refreshNow = RenderHelper.StartSchedule("Donated", refresh, Renderer.Tick)
end

return Renderer
