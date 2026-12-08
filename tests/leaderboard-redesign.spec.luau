-- Verification gate for the redesigned 3-monument world leaderboard rules.
local Rules = require(nodes["ReplicatedStorage.Shared.Util.LeaderboardRules"])

local passed, failed = 0, 0
local function test(name, callback)
	local ok, err = pcall(callback)
	if ok then
		passed += 1
		print("PASS " .. name)
	else
		failed += 1
		print("FAIL " .. name .. ": " .. tostring(err))
	end
end

local function sameColor(a, b)
	return math.abs(a.R - b.R) < 1e-4 and math.abs(a.G - b.G) < 1e-4 and math.abs(a.B - b.B) < 1e-4
end

test("Board titles use uniform Top naming for all three monuments", function()
	assert(Rules.TitleFor("Donated") == "Top Robux Donated", "expected Top Robux Donated")
	assert(Rules.TitleFor("Power") == "Top Power", "expected Top Power")
	assert(Rules.TitleFor("Playtime") == "Top Playtime", "expected Top Playtime")
end)

test("RankColor colors only Top 3 (#1 gold, #2 silver, #3 orange) and leaves #4+ white", function()
	assert(sameColor(Rules.RankColor(1), Color3.fromRGB(255, 215, 0)), "#1 must be gold")
	assert(sameColor(Rules.RankColor(2), Color3.fromRGB(216, 228, 250)), "#2 must be silver")
	assert(sameColor(Rules.RankColor(3), Color3.fromRGB(255, 122, 0)), "#3 must be bronze/orange")
	for rank = 4, 100 do
		assert(sameColor(Rules.RankColor(rank), Color3.fromRGB(255, 255, 255)), "#" .. rank .. " must be white")
	end
end)

test("CanvasHeight stops cleanly at the exact row count (e.g. 54) and caps at 100", function()
	assert(Rules.CanvasHeight(0) == 0, "empty board has 0 canvas height")
	local h1 = Rules.CanvasHeight(1)
	local h54 = Rules.CanvasHeight(54)
	local h100 = Rules.CanvasHeight(100)
	local h150 = Rules.CanvasHeight(150)
	assert(h1 == 56 + 12, "1 row height mismatch: " .. tostring(h1))
	assert(h54 == 54 * 56 + 53 * 6 + 12, "54-row canvas height must match 54 cards exactly: " .. tostring(h54))
	assert(h100 == 100 * 56 + 99 * 6 + 12, "100-row canvas height mismatch: " .. tostring(h100))
	assert(h150 == h100, "canvas height must cap at MAX_ROWS (100)")
end)

test("ClampSorted preserves smaller lists (54) and truncates lists over 100 to 100", function()
	local list54 = {}
	for i = 1, 54 do table.insert(list54, { UserId = i }) end
	local kept54 = Rules.ClampSorted(list54, 100)
	assert(#kept54 == 54, "expected 54 entries preserved, got " .. tostring(#kept54))

	local list140 = {}
	for i = 1, 140 do table.insert(list140, { UserId = i }) end
	local clamped = Rules.ClampSorted(list140, 100)
	assert(#clamped == 100, "expected 100 entries clamped, got " .. tostring(#clamped))
	assert(clamped[1].UserId == 1 and clamped[100].UserId == 100, "clamp must keep the top 100 in order")
end)

test("FormatRobux formats integer Robux amounts with thousands commas", function()
	assert(Rules.FormatRobux(0) == "0 R$", "got " .. Rules.FormatRobux(0))
	assert(Rules.FormatRobux(49) == "49 R$", "got " .. Rules.FormatRobux(49))
	assert(Rules.FormatRobux(1250) == "1,250 R$", "got " .. Rules.FormatRobux(1250))
	assert(Rules.FormatRobux(250000) == "250,000 R$", "got " .. Rules.FormatRobux(250000))
end)

test("Every leaderboard refreshes on one shared 5-minute cadence, staggered per board", function()
	assert(Rules.REFRESH_INTERVAL == 300, "REFRESH_INTERVAL must be 300 s, got " .. tostring(Rules.REFRESH_INTERVAL))
	local seen = {}
	local prev = -1
	for _, kind in ipairs(Rules.BOARD_ORDER) do
		local delay = Rules.FirstRefreshDelay(kind)
		assert(delay > prev, kind .. " must start after the board before it")
		assert(delay < Rules.REFRESH_INTERVAL, kind .. " first refresh must land inside the first interval")
		assert(not seen[delay], "two boards share a first-refresh tick")
		seen[delay] = true
		prev = delay
	end
	for _, kind in ipairs({ "Donated", "Power", "Playtime", "Thieves", "Hunters" }) do
		assert(table.find(Rules.BOARD_ORDER, kind), kind .. " must refresh on the shared cadence")
	end
end)

test("Footer shows the cadence hint, an m:ss countdown and the last good read", function()
	assert(Rules.FormatCountdown(300) == "5:00", "got " .. Rules.FormatCountdown(300))
	assert(Rules.FormatCountdown(59.2) == "1:00", "got " .. Rules.FormatCountdown(59.2))
	assert(Rules.FormatCountdown(7) == "0:07", "got " .. Rules.FormatCountdown(7))
	assert(Rules.FormatCountdown(-3) == "0:00", "got " .. Rules.FormatCountdown(-3))
	local before = Rules.FooterText(6, nil)
	assert(before == "Updates every 5 min · Next 0:06", "got " .. before)
	local after = Rules.FooterText(287, "03:15 PM")
	assert(after == "Updates every 5 min · Next 4:47 · Last 03:15 PM", "got " .. after)
end)

test("MergeTop keeps the stored page, lets higher live values win, and sorts stably", function()
	local stored = { [1] = 500, [2] = 300, [3] = 300 }
	local live = { [2] = 900, [4] = 100, [5] = 0 }
	local top = Rules.MergeTop(stored, live, 100)
	assert(#top == 4, "expected 4 rows (zero live value dropped), got " .. #top)
	assert(top[1].UserId == 2 and top[1].Value == 900, "live value above stored must win")
	assert(top[2].UserId == 1 and top[2].Value == 500, "stored row must survive")
	assert(top[3].UserId == 3 and top[4].UserId == 4, "rows must sort by value, ties by UserId")
	local lower = Rules.MergeTop({ [7] = 800 }, { [7] = 200 }, 100)
	assert(lower[1].Value == 800, "a lower live value must not replace the stored best")
	assert(#Rules.MergeTop(stored, {}, 2) == 2, "MergeTop must clamp to maxRows")
	-- A failed fetch keeps the last good page, so an empty live map still yields the stored rows.
	assert(#Rules.MergeTop(stored, {}, 100) == 3, "stored page alone must still fill the board")
end)

print(string.format("LeaderboardRedesign: %d passed, %d failed", passed, failed))
if failed > 0 then error("leaderboard redesign tests failed") end
