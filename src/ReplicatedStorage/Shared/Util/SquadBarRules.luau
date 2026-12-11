--!strict
-- Pure rules for the sent squad's HUD bar (GDD §4.6, Squad bar): its headline, the hybrid relic chip, the ledger
-- rows and rates, the recall confirm and the "While you were away" expand. No Roblox services, so specs run it.
-- The numbers come from the squad's DispatchLedger snapshot (Store.SquadLedger).
local SquadBarRules = {}

SquadBarRules.PER_HOUR_AFTER = 120 -- seconds sent before per-hour rates show ("Calculating…" until then)
SquadBarRules.AWAY_SECONDS = 600 -- the bar hidden this long auto-expands once when it shows again

-- 999 · 1.2K · 34.5K · 412.6K · 1.20M · 3.40B
function SquadBarRules.Short(n: number): string
	local v = math.max(0, n)
	if v >= 1e9 then return string.format("%.2fB", v / 1e9) end
	if v >= 1e6 then return string.format("%.2fM", v / 1e6) end
	if v >= 1e3 then return string.format("%.1fK", math.floor(v / 100) / 10) end
	return tostring(math.floor(v + 0.5))
end

-- 45s · 3m 12s · 1h 12m
function SquadBarRules.Duration(seconds: number): string
	local s = math.max(0, math.floor(seconds))
	if s < 60 then return `{s}s` end
	if s < 3600 then return `{s // 60}m {s % 60}s` end
	return `{s // 3600}h {(s % 3600) // 60}m`
end

-- The bar's headline. A sent squad's own state (current camp, boss) lives on the server; the bar says where it is.
function SquadBarRules.Headline(squadFloor: number, playerFloor: number, viewing: boolean): string
	if viewing then return `VIEWING F{squadFloor}` end
	if playerFloor == squadFloor then return `F{squadFloor} · YOU'RE HERE` end
	return `F{squadFloor} · PATROLLING`
end

export type Chip = { Text: string, Tone: "Slate" | "Gold" | "Warn", Tooltip: string }

-- The hybrid relic chip: relics only drop for a Master standing on the floor (GDD §2.5 item 7), and what is being
-- carried wins over that, because the satchel is what needs banking.
function SquadBarRules.RelicChip(squadFloor: number, playerFloor: number, carried: number, capacity: number): Chip
	if capacity > 0 and carried >= capacity then
		return { Text = "SATCHEL FULL · BANK AT SANCTUARY", Tone = "Warn",
			Tooltip = "Your Relic Satchel is full. Bank at a sanctuary to carry more." }
	end
	if carried > 0 then
		return { Text = `SATCHEL {carried}/{capacity}`, Tone = "Gold",
			Tooltip = "Bank your relics at a sanctuary. Carrying slows you down." }
	end
	if playerFloor == squadFloor then
		return { Text = "RELICS ON", Tone = "Gold",
			Tooltip = `Relics drop while you are on Floor {squadFloor}. Carry them in your Relic Satchel and bank them at a sanctuary.` }
	end
	return { Text = "RELICS OFF", Tone = "Slate",
		Tooltip = `Relics only drop while you are on Floor {squadFloor}. Visit to collect them and carry them in your Relic Satchel.` }
end

-- The snapshot the bar shows: the live one for this assignment, else nil.
function SquadBarRules.LiveLedger(snapshot: any?, squadFloor: number?): any?
	if type(snapshot) ~= "table" or squadFloor == nil then return nil end
	if snapshot.Ended ~= nil or snapshot.FloorId ~= squadFloor then return nil end
	return snapshot
end

-- Elapsed seconds, ticking on the client between updates: `receivedAt` and `now` are the client's clock.
function SquadBarRules.Elapsed(snapshot: any, receivedAt: number?, now: number): number
	local base = tonumber(snapshot.Elapsed) or 0
	if snapshot.Ended ~= nil or receivedAt == nil then return base end
	return base + math.max(0, now - receivedAt)
end

-- Per-hour rate of one kind, or nil while the squad has been out less than PER_HOUR_AFTER.
function SquadBarRules.PerHour(totals: { [string]: number }, kind: string, elapsed: number): number?
	if elapsed < SquadBarRules.PER_HOUR_AFTER then return nil end
	return (totals[kind] or 0) * 3600 / elapsed
end

export type Row = { Kind: string, Label: string, Total: string, PerHour: string }

-- The ledger table: Gold, Gems and Hero XP always; Stones and Pass XP once there are any.
function SquadBarRules.Rows(totals: { [string]: number }, elapsed: number): { Row }
	local rows: { Row } = {}
	for _, spec in {
		{ "Gold", "Gold", true }, { "Gems", "Gems", true }, { "HeroXp", "Hero XP", true },
		{ "Stones", "Promotion Stones", false }, { "PassXp", "Pass XP", false },
	} do
		local kind, label, always = spec[1] :: string, spec[2] :: string, spec[3] :: boolean
		local total = totals[kind] or 0
		if always or total > 0 then
			local rate = SquadBarRules.PerHour(totals, kind, elapsed)
			table.insert(rows, { Kind = kind, Label = label, Total = SquadBarRules.Short(total),
				PerHour = if rate then SquadBarRules.Short(rate) else "Calculating…" })
		end
	end
	return rows
end

-- "Kills 1,880 · Bosses 14 · Relics 4" (bosses and relics only once there are any).
function SquadBarRules.CountsLine(totals: { [string]: number }): string
	local function commas(n: number): string
		local s = tostring(math.floor(n + 0.5))
		return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
	end
	local parts = { `Kills {commas(totals.Kills or 0)}` }
	if (totals.Bosses or 0) > 0 then table.insert(parts, `Bosses {commas(totals.Bosses)}`) end
	if (totals.Relics or 0) > 0 then table.insert(parts, `Relics banked {commas(totals.Relics)}`) end
	return table.concat(parts, " · ")
end

-- The collapsed bar's rate chip: "+343.8K/h", or nil before rates show.
function SquadBarRules.GoldRate(totals: { [string]: number }, elapsed: number): string?
	local rate = SquadBarRules.PerHour(totals, "Gold", elapsed)
	return if rate and rate > 0 then `+{SquadBarRules.Short(rate)}/h` else nil
end

-- Recall ends the assignment and its ledger, so it asks first (Kit.Confirm, Soft tier).
function SquadBarRules.RecallConfirm(squadFloor: number, totals: { [string]: number }?): { Title: string, Body: string }
	local gold = totals and totals.Gold or 0
	local body = `Ends the Floor {squadFloor} assignment`
	if gold > 0 then body ..= ` · +{SquadBarRules.Short(gold)} Gold so far` end
	return { Title = "Recall squad?", Body = body }
end

-- True when the bar was hidden (hub, plot, a window) for AWAY_SECONDS or more and is showing again.
function SquadBarRules.ShouldAutoExpand(hiddenSince: number?, now: number): boolean
	return hiddenSince ~= nil and now - hiddenSince >= SquadBarRules.AWAY_SECONDS
end

-- What the squad earned while the bar was hidden: "+12.4K Gold · +40 Gems · +3.2K Hero XP". Empty if nothing.
function SquadBarRules.AwayLine(before: { [string]: number }?, after: { [string]: number }): string
	local parts = {}
	for _, spec in { { "Gold", "Gold" }, { "Gems", "Gems" }, { "HeroXp", "Hero XP" } } do
		local delta = (after[spec[1]] or 0) - (before and before[spec[1]] or 0)
		if delta > 0 then table.insert(parts, `+{SquadBarRules.Short(delta)} {spec[2]}`) end
	end
	return table.concat(parts, " · ")
end

-- The Floor Selector's travel button on the squad's floor: "JOIN SQUAD · F12" (nil means the usual label).
function SquadBarRules.TravelLabel(selected: number, squadFloor: number?, playerFloor: number): string?
	if squadFloor == nil or selected ~= squadFloor or playerFloor == squadFloor then return nil end
	return `JOIN SQUAD · F{squadFloor}`
end

return table.freeze(SquadBarRules)
