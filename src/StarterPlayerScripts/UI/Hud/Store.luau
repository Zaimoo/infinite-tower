--!strict
-- StarterPlayerScripts/UI/Hud/Store.luau
-- Client-side read model for the Phase 5 HUD: the latest synced profile and onboarding step, with
-- one Changed signal. The server stays authoritative; this only mirrors what it sends.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local ProfileDeltaSync = Remotes:WaitForChild("SyndicateRemotes"):WaitForChild("ProfileDeltaSync") :: RemoteEvent
local DispatchLedger = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"):WaitForChild("DispatchLedger"))

local Store = {}

local changed = Instance.new("BindableEvent")
Store.Changed = changed.Event

Store.Profile = nil :: any
Store.GuideV2 = false
Store.GuideVisible = true
Store.GoalCollapsed = false -- the Next Goal card folded to its header strip; a new goal unfolds it
Store.GuideRevision = 0
Store.Goal = nil :: any -- OnboardingSync.Step, or nil once the chain is complete
Store.Revision = 0
Store.DrawerExpanded = false -- the player's Squad drawer choice, kept for the session
Store.ModalFocus = false
Store.SquadAssignment = nil :: number?
-- The sent squad's ledger (DispatchLedger snapshot). The last one stays after the assignment ends (Ended set), so a
-- summary can show it; the squad bar shows it only while it matches the current assignment.
Store.SquadLedger = nil :: any
Store.SquadLedgerReceivedAt = nil :: number? -- os.clock() when SquadLedger arrived, so its elapsed time can tick
Store.PlayerFloorId = 0 :: number
Store.ViewingSquad = false :: boolean
-- Where the Squad drawer (with its currency bar and Assign button) ends, in px from the screen's left
-- and bottom edges. HudApp writes these on render; banners read them to stay clear of the drawer.
Store.DrawerRight = 0 :: number
Store.DrawerTop = 0 :: number

local function bump()
	Store.Revision += 1
	changed:Fire(Store.Revision)
end

local guideRemote: RemoteEvent? = nil

function Store.GuideAction(action: string)
	if action == "Show" then
		Store.GuideVisible = not Store.GuideVisible
		bump()
	elseif action == "Snooze" or action == "Resume" or action == "Skip" then
		if action == "Resume" then Store.GuideVisible = true; bump() end
		local remote = guideRemote
		if remote then remote:FireServer(action, if action == "Snooze" and Store.Goal then Store.Goal.Id else nil) end
	end
end

function Store.SetGoalCollapsed(collapsed: boolean)
	if Store.GoalCollapsed == collapsed then return end
	Store.GoalCollapsed = collapsed
	bump()
end

function Store.SetModalFocus(isFocused: boolean)
	if Store.ModalFocus == isFocused then return end
	Store.ModalFocus = isFocused
	bump()
end

function Store.SetTowerState(playerFloorId: number, squadAssignment: number?)
	if Store.PlayerFloorId == playerFloorId and Store.SquadAssignment == squadAssignment then return end
	Store.PlayerFloorId = playerFloorId
	Store.SquadAssignment = squadAssignment
	bump()
end

-- Accepts a newer ledger only (DispatchLedger.Accept), whether it arrives before or after the assignment update.
function Store.SetSquadLedger(ledger: any)
	if not DispatchLedger.Accept(Store.SquadLedger, ledger) then return end
	Store.SquadLedger = ledger
	Store.SquadLedgerReceivedAt = os.clock()
	bump()
end

function Store.SetViewingSquad(isViewing: boolean)
	if Store.ViewingSquad == isViewing then return end
	Store.ViewingSquad = isViewing
	bump()
end

-- HUDController merges Pit deltas into _G.CurrentProfile; read it after that handler has run.
ProfileDeltaSync.OnClientEvent:Connect(function(profile: any)
	task.defer(function()
		-- HUDController owns the cached profile and has already applied a delta to it by now.
		Store.Profile = _G.CurrentProfile or (type(profile) == "table" and not profile._Delta and profile) or Store.Profile
		bump()
	end)
end)

task.spawn(function()
	local progression = Remotes:WaitForChild("ProgressionRemotes", 30)
	local sync = progression and progression:WaitForChild("OnboardingSync", 30)
	if sync and sync:IsA("RemoteEvent") then
		guideRemote = sync
		sync.OnClientEvent:Connect(function(message: any)
			if type(message) ~= "table" or type(message.Revision) ~= "number" or message.Revision <= Store.GuideRevision then return end
			local previous = Store.Goal
			Store.GuideRevision = message.Revision
			Store.GuideV2 = message.V2 == true
			Store.Goal = if type(message.Step) == "table" then message.Step else nil
			if Store.Goal and (not previous or previous.Id ~= Store.Goal.Id) then
				Store.GuideVisible = true
				Store.GoalCollapsed = false
			end
			bump()
		end)
		sync:FireServer("Refresh")
	end
end)

if _G.CurrentProfile then
	Store.Profile = _G.CurrentProfile
end

return Store
