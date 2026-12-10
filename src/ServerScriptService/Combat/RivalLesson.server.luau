--!strict
-- ServerScriptService/Combat/RivalLesson.server.luau
-- The Rival Master lesson (docs/first-session-and-social-plan.md A7, GDD §4.7 and §6.1): every new
-- Master's first theft and bounty duel, against a server-run rival.
--
--   WAITING   on a Tower floor 2-4, out of any sanctuary, a Rival Master instantly appears ahead of
--             the player and drops its relic. Only this player may take it (RelicService TrainingFor);
--             taking it is a real theft with a private, training bounty (CombatSimulation registerPickup).
--   DUELING   the moment the player picks up the relic (RelicService -> RivalLesson.OnRelicPickedUp),
--             the Rival snaps beside them and starts the real bounty duel immediately (no slow chase
--             that can fall behind or lose to sanctuary banking). If the Rival wins, it lets the
--             relic go anyway: the lesson never ends on a loss.
--   LEAVING   the Rival walks off and is removed.
--
-- The lesson runs once per profile (guide fact Steal, via the RelicStolen guide event); an
-- abandoned attempt (the player leaves the floor or never takes the relic) cleans up and tries
-- again quickly on their next eligible floor. The guide reads RelicWaiting / Hunting (_G.RivalLesson).

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Core = script.Parent.Parent:WaitForChild("Core")
local Tower = require(Core:WaitForChild("TowerFloorService"))
local HeroNavigation = require(Core:WaitForChild("HeroNavigation"))

local RIVAL_NAME = "Rival Master"
-- The Rival's squad: one Common hero at level 1, so a new Master's showcase hero wins comfortably.
-- The duel also holds both squads to the player's Rift Attunement cap (the rival's MaxFloorReached).
local ROSTER = { { TemplateId = "hero_shurn", Level = 1 } }
local RELIC_TIER = "MANA_GEODE"
local FLOORS = { min = 2, max = 4 } -- the lesson happens on the first of these floors a player visits
local DROP_DISTANCES = { 10, 7, 5 } -- studs ahead of the player (tries preferred distance first)
local STAND_OFFSET = 4.5 -- the Rival stands just past the dropped relic facing the player
local CLAIM_OFFSET = 6 -- studs beside the player where the Rival snaps when starting the duel
local WAIT_SECONDS = 120 -- the relic waits this long for the player before the attempt is abandoned
local LEAVE_SECONDS = 2.5
local RETRY_SECONDS = 5
local SPOT_RETRY_SECONDS = 1.5
local POLL_INTERVAL = 0.25
local MAX_ATTEMPTS = 5 -- per session

type Phase = "ARRIVING" | "WAITING" | "HUNTING" | "DUELING" | "LEAVING"
type Lesson = {
	Phase: Phase,
	Rival: any, -- CombatSimulation's stand-in Master
	Body: Model?,
	FloorId: number,
	RoomGeneration: number,
	Drop: Vector3, -- feet position of the relic
	Approach: Vector3, -- where the Rival stands near the drop, and leaves to
	RelicId: number?,
	Stole: boolean,
	Armed: boolean,
	Until: number, -- the current phase's deadline
}

local Lessons: { [Player]: Lesson } = {}
local Attempts: { [Player]: number } = {}
local NextTry: { [Player]: number } = {}

local function services(): (any, any, any)
	return _G.CombatSimulation, _G.RelicService, _G.DataManager
end

local function rootOf(player: Player): BasePart?
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function inSafeZone(state: any, position: Vector3): boolean
	local zone = Tower.GetSafety(state, position)
	return zone.CombatSafe == true or zone.CanBankCargo == true
end

local function flatDistance(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

-- The flat direction from `from` to `to`, or `fallback` when they (nearly) coincide.
local function towards(from: Vector3, to: Vector3, fallback: Vector3): Vector3
	local d = Vector3.new(to.X - from.X, 0, to.Z - from.Z)
	return if d.Magnitude > 0.5 then d.Unit else fallback
end

-- A spot directly ahead of the player's movement (or facing) on the same floor, off any sanctuary.
-- Returns (drop feet, stand feet).
local function findSpot(state: any, root: BasePart): (Vector3?, Vector3?)
	local vel = root.AssemblyLinearVelocity
	local flatVel = Vector3.new(vel.X, 0, vel.Z)
	local flat: Vector3
	if flatVel.Magnitude > 2 then
		flat = flatVel.Unit
	else
		local look = root.CFrame.LookVector
		local flatLook = Vector3.new(look.X, 0, look.Z)
		flat = if flatLook.Magnitude > 0.1 then flatLook.Unit else Vector3.new(0, 0, -1)
	end
	for _, dist in DROP_DISTANCES do
		for _, angle in { 0, 35, -35, 70, -70, 120, -120, 180 } do
			local dir = CFrame.Angles(0, math.rad(angle), 0):VectorToWorldSpace(flat)
			local drop = HeroNavigation.PlaceNear(root.Position, dir * dist)
			local context = Tower.ContextAt(drop + Vector3.new(0, 3, 0))
			if flatDistance(drop, root.Position) >= dist * 0.5 and Tower.Same(context, state)
				and not inSafeZone(state, drop + Vector3.new(0, 3, 0)) then
				local stand = HeroNavigation.PlaceNear(drop + Vector3.new(0, 3, 0), dir * STAND_OFFSET)
				return drop, stand
			end
		end
	end
	return nil, nil
end

local function pivotFacing(model: Model, feetPos: Vector3, lookAtPos: Vector3)
	local at = feetPos + Vector3.new(0, 3, 0)
	local target = Vector3.new(lookAtPos.X, at.Y, lookAtPos.Z)
	local cf = if (target - at).Magnitude > 0.25 then CFrame.lookAt(at, target) else CFrame.new(at)
	model:PivotTo(cf)
	local bodyRoot = model:FindFirstChild("HumanoidRootPart")
	if bodyRoot and bodyRoot:IsA("BasePart") then
		bodyRoot.AssemblyLinearVelocity = Vector3.zero
		bodyRoot.AssemblyAngularVelocity = Vector3.zero
	end
end

-- The Rival's body: a plain avatar with its name over its head. Cosmetic: the duel uses its
-- server-run squad, never this model. nil if the avatar can't be built (the lesson still runs).
local function buildBody(at: Vector3, player: Player, facePos: Vector3): Model?
	local ok, model = pcall(function()
		local description = Instance.new("HumanoidDescription")
		local navy, crimson = Color3.fromRGB(28, 32, 52), Color3.fromRGB(150, 32, 44)
		description.TorsoColor = crimson
		description.LeftArmColor, description.RightArmColor = navy, navy
		description.LeftLegColor, description.RightLegColor = navy, navy
		return Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	end)
	if not ok or not model then return nil end
	model.Name = "RivalMaster"
	model:SetAttribute("RivalFor", player.UserId) -- the onboarding guide finds this player's Rival by it
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayName = RIVAL_NAME
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None -- the plate below replaces it
		humanoid.WalkSpeed = 18
	end
	-- A crimson plate in the Loot Thief tag's style, so the Rival reads as "another Master", not a mob.
	local head = model:FindFirstChild("Head")
	if head then
		local plate = Instance.new("BillboardGui")
		plate.Name = "RivalTag"
		plate.Size = UDim2.fromOffset(170, 30)
		plate.StudsOffset = Vector3.new(0, 3.2, 0)
		plate.AlwaysOnTop = true
		plate.MaxDistance = 220
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.GothamBlack
		label.Text = "RIVAL MASTER"
		label.TextColor3 = Color3.fromRGB(255, 96, 96)
		label.TextStrokeTransparency = 0.35
		label.TextSize = 18
		label.Parent = plate
		plate.Parent = head
	end
	pivotFacing(model, at, facePos)
	model.Parent = Workspace
	local root = model:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		pcall(function() root:SetNetworkOwner(nil) end)
	end
	return model
end

local function walk(body: Model?, target: Vector3, speed: number?)
	local humanoid = body and body:FindFirstChildOfClass("Humanoid")
	if not humanoid then return end
	if speed then humanoid.WalkSpeed = speed end
	humanoid:MoveTo(target)
end

local function bodyPosition(lesson: Lesson): Vector3
	local body = lesson.Body
	local root = body and body:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root.Position else lesson.Drop + Vector3.new(0, 3, 0)
end

local function nudgeGuide(player: Player)
	local _, _, dm = services()
	if dm and dm.ReportProgress then dm.ReportProgress(player, "RivalLesson") end
end

-- Ends a lesson. `finished`: the player stole the relic, so the lesson is done for good;
-- otherwise the attempt was abandoned and may be tried again.
local function finish(player: Player, lesson: Lesson, finished: boolean)
	local combat, relics, dm = services()
	Lessons[player] = nil
	if lesson.RelicId and relics and not lesson.Stole then relics.RemoveRelic(lesson.RelicId) end
	if combat and lesson.Rival then combat.DismissRival(lesson.Rival) end
	local body = lesson.Body
	if body then
		walk(body, lesson.Approach, 18)
		task.delay(LEAVE_SECONDS, function() body:Destroy() end)
	end
	if finished then
		-- If the Rival never got its duel (the player banked the relic first), the step still passes.
		if dm and dm.ReportProgress then dm.ReportProgress(player, "DuelLesson") end
		-- Say what the lesson was: the same rules hold between real Masters.
		if dm and player.Parent == Players then
			task.delay(3, function()
				if player.Parent == Players then
					dm.SendToast(player, "That's a bounty duel|Steal a relic and any Master nearby can duel you for it", "INFO")
				end
			end)
		end
	else
		Attempts[player] = (Attempts[player] or 0) + 1
		NextTry[player] = os.clock() + RETRY_SECONDS
	end
	nudgeGuide(player)
end

local function eligible(player: Player, now: number): (any, BasePart?)
	local combat, relics, dm = services()
	if not combat or not relics or not dm or not dm.RivalLessonDue then return nil, nil end
	if (Attempts[player] or 0) >= MAX_ATTEMPTS or now < (NextTry[player] or 0) then return nil, nil end
	if not dm.RivalLessonDue(player) then return nil, nil end
	local state = Tower.GetState(player)
	if state.FloorId < FLOORS.min or state.FloorId > FLOORS.max or Tower.IsTransitioning(player) then return nil, nil end
	local root = rootOf(player)
	local char = player.Character
	if not root or not char or char:GetAttribute("CarryingRelic") ~= nil or char:GetAttribute("IsLootThief") == true then return nil, nil end
	if char:GetAttribute("SquadWiped") == true or combat.IsInDuel(player) or combat.StandingHeroes(player, state) < 1 then return nil, nil end
	if inSafeZone(state, root.Position) then return nil, nil end
	return state, root
end

local function dropRelic(player: Player, lesson: Lesson, now: number)
	local _, relics, dm = services()
	local relic = relics.SpawnRelic(RELIC_TIER, lesson.Drop, lesson.Rival.UserId)
	relic.TrainingFor = player.UserId
	relic.KillerName = RIVAL_NAME
	relic.LockedUserId, relic.LockExpiresAt, relic.LockKind = nil, 0, nil -- the Rival fumbled it: no seal
	if relic.Prompt then relic.Prompt.Enabled = true end
	if relic.Part then relic.Part:SetAttribute("TrainingFor", player.UserId) end -- the guide's trail finds it by this
	lesson.RelicId = relic.RelicId
	lesson.Phase = "WAITING"
	lesson.Until = now + WAIT_SECONDS
	dm.SendToast(player, "A Rival Master dropped a relic|Grab it: stealing triggers a bounty duel", "WARN")
	nudgeGuide(player)
end

local function findClaimSpot(root: BasePart, body: Model?, dir: Vector3): Vector3
	-- Keep the Rival in place when already standing right beside the player.
	if body then
		local bRoot = body:FindFirstChild("HumanoidRootPart")
		if bRoot and bRoot:IsA("BasePart") then
			local dist = flatDistance(bRoot.Position, root.Position)
			if dist >= 3.5 and dist <= 10 then
				return bRoot.Position - Vector3.new(0, 3, 0)
			end
		end
	end
	-- Temporarily disable CanQuery on the Rival's own avatar so PlaceNear never self-blocks onto the player.
	local disabledParts: { BasePart } = {}
	if body then
		for _, desc in ipairs(body:GetDescendants()) do
			if desc:IsA("BasePart") and desc.CanQuery then
				desc.CanQuery = false
				table.insert(disabledParts, desc)
			end
		end
	end
	local picked: Vector3? = nil
	for _, angle in { 0, 45, -45, 90, -90, 135, -135, 180 } do
		local testDir = CFrame.Angles(0, math.rad(angle), 0):VectorToWorldSpace(dir)
		local cand = HeroNavigation.PlaceNear(root.Position, testDir * CLAIM_OFFSET)
		if flatDistance(cand, root.Position) >= 3.0 then
			picked = cand
			break
		end
	end
	for _, part in ipairs(disabledParts) do
		part.CanQuery = true
	end
	return picked or (root.Position + dir * CLAIM_OFFSET - Vector3.new(0, 3, 0))
end

-- Instant catch-up: snaps the Rival directly beside the player and launches the bounty duel
-- immediately so the Rival never falls behind or loses the duel to sanctuary banking.
local function claimBounty(player: Player, lesson: Lesson)
	if Lessons[player] ~= lesson or lesson.Phase == "DUELING" then
		return
	end
	local combat = _G.CombatSimulation
	if not combat then
		finish(player, lesson, true)
		return
	end
	lesson.Stole = true
	if Tower.CancelPending then
		Tower.CancelPending(player, "CARGO_CHANGED")
	end
	local root = rootOf(player)
	local claimFeet: Vector3
	if root then
		local look = root.CFrame.LookVector
		local flatLook = Vector3.new(look.X, 0, look.Z)
		local fallbackDir = if flatLook.Magnitude > 0.1 then flatLook.Unit else Vector3.new(0, 0, -1)
		local dir = if lesson.Body then towards(root.Position, bodyPosition(lesson), fallbackDir) else fallbackDir
		claimFeet = findClaimSpot(root, lesson.Body, dir)
		lesson.Rival.Position = claimFeet + Vector3.new(0, 3, 0)
		if lesson.Body then
			pivotFacing(lesson.Body, claimFeet, root.Position)
		end
	else
		claimFeet = lesson.Drop
		lesson.Rival.Position = bodyPosition(lesson)
	end
	if not lesson.Armed then
		lesson.Armed = true
		combat.ArmRival(lesson.Rival, ROSTER)
	end
	local contest = combat.Contests[player.UserId]
	local ok, reason = false, "Missing training contest"
	if contest ~= nil and contest.Training == true then
		ok, reason = combat.StartRivalDuel(lesson.Rival, contest)
	end
	if ok then
		lesson.Phase = "DUELING"
		nudgeGuide(player)
	else
		warn("[RivalLesson] instant duel failed for " .. player.Name .. ": " .. tostring(reason))
		finish(player, lesson, true)
	end
end

local function begin(player: Player, state: any, root: BasePart, now: number)
	local combat, _, dm = services()
	local drop, stand = findSpot(state, root)
	if not drop or not stand then
		NextTry[player] = now + SPOT_RETRY_SECONDS -- try again shortly once the player clears the doorway
		return
	end
	local profile = dm.GetProfile(player)
	-- The Rival has no squad until it claims the bounty (CombatSimulation.ArmRival).
	local rival = combat.CreateRival(RIVAL_NAME, stand + Vector3.new(0, 3, 0), state.FloorId, state.RoomGeneration, {},
		profile and profile.MaxFloorReached or state.FloorId)
	local lesson: Lesson = {
		Phase = "WAITING", Rival = rival, Body = nil, FloorId = state.FloorId, RoomGeneration = state.RoomGeneration,
		Drop = drop, Approach = stand, RelicId = nil, Stole = false, Armed = false, Until = now + WAIT_SECONDS,
	}
	Lessons[player] = lesson
	dropRelic(player, lesson, now)
	task.spawn(function()
		local body = buildBody(stand, player, drop)
		if Lessons[player] ~= lesson then
			if body then body:Destroy() end
			return
		end
		lesson.Body = body
		if body and lesson.Phase == "DUELING" then
			local curRoot = rootOf(player)
			if curRoot then
				pivotFacing(body, lesson.Rival.Position - Vector3.new(0, 3, 0), curRoot.Position)
			end
		end
	end)
end

local function step(player: Player, lesson: Lesson, now: number)
	local combat, relics = services()
	local state = Tower.GetState(player)
	local onFloor = state.FloorId == lesson.FloorId and state.RoomGeneration == lesson.RoomGeneration
	if lesson.Phase == "ARRIVING" then
		if not onFloor then finish(player, lesson, false) return end
		dropRelic(player, lesson, now)
	elseif lesson.Phase == "WAITING" then
		local relic = lesson.RelicId and relics.GetRelic(lesson.RelicId)
		if relic and relic.Carrier == player then
			claimBounty(player, lesson)
		elseif not relic or not onFloor or now >= lesson.Until then
			finish(player, lesson, false)
		end
	elseif lesson.Phase == "HUNTING" then
		claimBounty(player, lesson)
	elseif lesson.Phase == "DUELING" then
		local contest = combat.Contests[player.UserId]
		if not combat.IsInDuel(player) and (not contest or contest.Status ~= "DUELING") then
			finish(player, lesson, true)
		end
	end
end

local RivalLesson = {}

-- Immediate pickup hook called by RelicService.TryPickupRelic so the Rival claims the bounty
-- and opens the duel on the very same frame without waiting for the poll loop or a chase.
function RivalLesson.OnRelicPickedUp(player: Player, relicId: number)
	local lesson = Lessons[player]
	if not lesson or lesson.RelicId ~= relicId then
		return
	end
	if lesson.Phase == "WAITING" or lesson.Phase == "HUNTING" then
		claimBounty(player, lesson)
	end
end

-- The lesson's relic lies on the ground for this player (the guide's Steal step).
function RivalLesson.RelicWaiting(player: Player): boolean
	local lesson = Lessons[player]
	return lesson ~= nil and lesson.Phase == "WAITING"
end

-- The running lesson's phase ("ARRIVING", "WAITING", "HUNTING", "DUELING", "LEAVING"), or nil.
function RivalLesson.Phase(player: Player): string?
	local lesson = Lessons[player]
	return lesson and lesson.Phase
end

-- The lesson can still start this session: it is due and the attempts are not used up. The guide only
-- says "a rival waits" while this holds.
function RivalLesson.CanStart(player: Player): boolean
	local _, _, dm = services()
	return (Attempts[player] or 0) < MAX_ATTEMPTS and dm ~= nil and dm.RivalLessonDue ~= nil and dm.RivalLessonDue(player)
end

-- A lesson is running for this player in any phase (OnboardingService waits for it before settling
-- a Duel step that can no longer be played).
function RivalLesson.Active(player: Player): boolean
	return Lessons[player] ~= nil
end

-- The Rival is coming for its relic, or duelling for it (the guide's Duel step).
function RivalLesson.Hunting(player: Player): boolean
	local lesson = Lessons[player]
	return lesson ~= nil and (lesson.Phase == "HUNTING" or lesson.Phase == "DUELING")
end

_G.RivalLesson = RivalLesson

Players.PlayerRemoving:Connect(function(player)
	local lesson = Lessons[player]
	if lesson then finish(player, lesson, false) end
	Attempts[player] = nil
	NextTry[player] = nil
end)

task.spawn(function()
	while true do
		task.wait(POLL_INTERVAL)
		local now = os.clock()
		for _, player in Players:GetPlayers() do
			local lesson = Lessons[player]
			if lesson then
				local ok, err = pcall(step, player, lesson, now)
				if not ok then
					warn("[RivalLesson] " .. tostring(err))
					if Lessons[player] == lesson then finish(player, lesson, false) end
				end
			else
				local state, root = eligible(player, now)
				if state and root then
					local ok, err = pcall(begin, player, state, root, now)
					if not ok then
						warn("[RivalLesson] " .. tostring(err))
						NextTry[player] = now + RETRY_SECONDS
					end
				end
			end
		end
	end
end)
