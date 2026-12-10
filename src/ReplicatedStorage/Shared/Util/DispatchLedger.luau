--!strict
-- What a sent squad has actually earned since it was assigned (docs/squad-patrol-plan PR-3). The server adds to it at
-- the moment each reward is credited, after every multiplier, wherever the Master is; the client only shows it.
--
-- The old tracker summed kill Gold and Gems on its own, reported at most every 30 s, threw away the unsent tail on
-- recall, stopped counting while the Master visited the squad's floor, and ignored XP, Promotion Stones, Pass XP,
-- boss payouts and relics.
local DispatchLedger = {}

DispatchLedger.SEND_INTERVAL = 1 -- seconds between two updates to the client
DispatchLedger.MIN_RATE_SECONDS = 60 -- per-hour rates use at least this much elapsed time, so the first kill can't read as millions an hour

-- Everything the ledger counts. Gold, Gems, HeroXp, Stones and PassXp are amounts credited; Kills, Bosses and Relics
-- are counts (Relics: relics from the squad's floor banked while it was assigned).
DispatchLedger.KINDS = { "Gold", "Gems", "HeroXp", "Stones", "PassXp", "Kills", "Bosses", "Relics" }
local known: { [string]: boolean } = {}
for _, kind in DispatchLedger.KINDS do
	known[kind] = true
end

export type Ledger = {
	AssignmentId: number,
	FloorId: number,
	StartedAt: number,
	Revision: number,
	Totals: { [string]: number },
	Ended: string?,
	EndedAt: number?,
}

-- What the client receives.
export type Snapshot = {
	AssignmentId: number,
	FloorId: number,
	Revision: number,
	Elapsed: number,
	Totals: { [string]: number },
	Ended: string?,
}

function DispatchLedger.New(assignmentId: number, floorId: number, now: number): Ledger
	local totals = {}
	for _, kind in DispatchLedger.KINDS do
		totals[kind] = 0
	end
	return { AssignmentId = assignmentId, FloorId = floorId, StartedAt = now, Revision = 0, Totals = totals }
end

-- Adds a credited amount. Ignores unknown kinds, amounts that aren't positive finite numbers, and a finished ledger.
-- Returns whether anything changed.
function DispatchLedger.Add(ledger: Ledger, kind: string, amount: number?): boolean
	if ledger.Ended ~= nil or not known[kind] or type(amount) ~= "number" then
		return false
	end
	if amount ~= amount or amount <= 0 or amount == math.huge then
		return false
	end
	ledger.Totals[kind] += amount
	ledger.Revision += 1
	return true
end

-- Closes the ledger for good: RECALL, ASSIGN (sent elsewhere), RAID, EMPTY (no heroes left) or WIPED.
function DispatchLedger.Finish(ledger: Ledger, reason: string, now: number)
	if ledger.Ended ~= nil then
		return
	end
	ledger.Ended = reason
	ledger.EndedAt = now
	ledger.Revision += 1
end

function DispatchLedger.Snapshot(ledger: Ledger, now: number): Snapshot
	local endAt = ledger.EndedAt or now
	return {
		AssignmentId = ledger.AssignmentId,
		FloorId = ledger.FloorId,
		Revision = ledger.Revision,
		Elapsed = math.max(0, endAt - ledger.StartedAt),
		Totals = table.clone(ledger.Totals),
		Ended = ledger.Ended,
	}
end

-- Client: whether an incoming snapshot replaces the one shown. A later assignment always wins; within one
-- assignment only a newer revision does, so a late or repeated update never rolls the numbers back.
function DispatchLedger.Accept(current: Snapshot?, incoming: any): boolean
	if type(incoming) ~= "table" or type(incoming.AssignmentId) ~= "number" or type(incoming.Revision) ~= "number"
		or type(incoming.FloorId) ~= "number" or type(incoming.Totals) ~= "table" then
		return false
	end
	if current == nil or incoming.AssignmentId > current.AssignmentId then
		return true
	end
	return incoming.AssignmentId == current.AssignmentId and incoming.Revision > current.Revision
end

-- Per-hour rate of one kind.
function DispatchLedger.PerHour(snapshot: Snapshot, kind: string): number
	local total = snapshot.Totals[kind] or 0
	return total * 3600 / math.max(snapshot.Elapsed, DispatchLedger.MIN_RATE_SECONDS)
end

-- The receipt line for a finished ledger, e.g. "+12,400 Gold · +85 Gems · +3,200 Hero XP · +2 Stones". Empty when
-- nothing was earned.
local function commas(n: number): string
	local s = tostring(math.floor(n + 0.5))
	local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (formatted:gsub("^,", ""))
end
function DispatchLedger.ReceiptLine(snapshot: Snapshot): string
	local parts = {}
	local function add(kind: string, singular: string, plural: string)
		local n = snapshot.Totals[kind] or 0
		if n > 0 then
			table.insert(parts, "+" .. commas(n) .. " " .. (if math.floor(n + 0.5) == 1 then singular else plural))
		end
	end
	add("Gold", "Gold", "Gold")
	add("Gems", "Gem", "Gems")
	add("HeroXp", "Hero XP", "Hero XP")
	add("Stones", "Stone", "Stones")
	add("Relics", "relic", "relics")
	return table.concat(parts, " · ")
end

return DispatchLedger
