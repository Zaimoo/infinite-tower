--!nocheck
-- tests/studio-trailer-client.luau: client half of the trailer shot director (Studio playtests only).
--
-- Runs as a LocalScript (so it shares the game's client _G) and creates ReplicatedStorage.TrailerClientBridge, a
-- client-local BindableFunction. From the Client datamodel: bridge:Invoke(command, args).
--   hud        { Show = bool, Keep = {names} }   hide or show every ScreenGui (and the core GUI)
--   call       { Name = "OpenFortressBranch", Args = {...} }   call a client _G function
--   dolly      { From = CFrame, To = CFrame, Duration, FovFrom, FovTo, Ease }
--   orbit      { Focus = Vector3 | "master", Radius, Height, From (deg), To (deg), Duration, Fov, LookOffset }
--   chase      { Offset = Vector3 (master space), LookAhead, Duration, Fov, Smooth }
--   release    {}   back to the game's own camera
--   move       { To = Vector3, Sprint = bool }   walk the Master (Humanoid:MoveTo)
assert(game:GetService("RunService"):IsStudio(), "Studio only")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local active: RBXScriptConnection? = nil
local hiddenGuis = {}

local function root(): BasePart?
	local c = player.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

local EASE = {
	linear = function(t) return t end,
	inOut = function(t) return t * t * (3 - 2 * t) end,
	out = function(t) return 1 - (1 - t) ^ 3 end,
	["in"] = function(t) return t ^ 3 end,
}

local function stop()
	if active then active:Disconnect() active = nil end
end

local function run(duration: number, step: (number, number) -> ())
	stop()
	camera = workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Scriptable
	local t0 = os.clock()
	RunService:BindToRenderStep("TrailerCam", Enum.RenderPriority.Last.Value + 10, function(dt)
		-- Studio MCP resets CameraType to Custom after every execute_luau, so re-assert it each frame.
		if camera.CameraType ~= Enum.CameraType.Scriptable then camera.CameraType = Enum.CameraType.Scriptable end
		local alpha = math.clamp((os.clock() - t0) / math.max(duration, 0.001), 0, 1)
		step(alpha, dt)
	end)
	-- BindToRenderStep returns nothing; keep a handle we can disconnect.
	active = { Disconnect = function() RunService:UnbindFromRenderStep("TrailerCam") end } :: any
	return true
end

local function focusPos(focus)
	if focus == "master" or focus == nil then
		local r = root()
		return r and r.Position or Vector3.zero
	end
	if typeof(focus) == "Instance" then return focus:GetPivot().Position end
	return focus
end

local commands = {}

function commands.hud(args)
	local show = args and args.Show
	local keep = {}
	for _, n in (args and args.Keep) or {} do keep[n] = true end
	local pg = player:WaitForChild("PlayerGui")
	if show then
		for gui, was in hiddenGuis do if gui.Parent then gui.Enabled = was end end
		hiddenGuis = {}
		pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.All, true)
	else
		for _, gui in pg:GetChildren() do
			if gui:IsA("ScreenGui") and not keep[gui.Name] and gui.Enabled then
				hiddenGuis[gui] = true
				gui.Enabled = false
			end
		end
		pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.All, false)
	end
	return true
end

function commands.guis()
	local out = {}
	for _, gui in player.PlayerGui:GetChildren() do
		if gui:IsA("ScreenGui") then table.insert(out, gui.Name .. (if gui.Enabled then "" else " (off)")) end
	end
	return out
end

function commands.call(args)
	local fn = _G[args.Name]
	assert(type(fn) == "function", "no _G." .. tostring(args.Name))
	return fn(table.unpack(args.Args or {}))
end

function commands.global(args)
	local v = _G[args.Name]
	return if type(v) == "table" then "table" else v
end

function commands.dolly(args)
	local ease = EASE[args.Ease or "inOut"]
	local fovA, fovB = args.FovFrom or args.Fov or 70, args.FovTo or args.Fov or args.FovFrom or 70
	return run(args.Duration or 3, function(a)
		local e = ease(a)
		camera.CFrame = args.From:Lerp(args.To, e)
		camera.FieldOfView = fovA + (fovB - fovA) * e
	end)
end

function commands.orbit(args)
	local ease = EASE[args.Ease or "inOut"]
	local r, h = args.Radius or 20, args.Height or 6
	local r2, h2 = args.RadiusTo or r, args.HeightTo or h
	local a0, a1 = math.rad(args.From or 0), math.rad(args.To or 90)
	local lookOffset = args.LookOffset or Vector3.new(0, 3, 0)
	local fovA, fovB = args.Fov or 60, args.FovTo or args.Fov or 60
	local fixed = if args.Focus ~= "master" and typeof(args.Focus) ~= "Instance" then args.Focus else nil
	return run(args.Duration or 4, function(a)
		local e = ease(a)
		local f = fixed or focusPos(args.Focus)
		local ang = a0 + (a1 - a0) * e
		local rr, hh = r + (r2 - r) * e, h + (h2 - h) * e
		local pos = f + Vector3.new(math.cos(ang) * rr, hh, math.sin(ang) * rr)
		camera.CFrame = CFrame.lookAt(pos, f + lookOffset)
		camera.FieldOfView = fovA + (fovB - fovA) * e
	end)
end

-- Smoothed chase camera in the Master's facing space.
function commands.chase(args)
	local offset = args.Offset or Vector3.new(0, 5, 14)
	local lookAhead = args.LookAhead or 12
	local smooth = args.Smooth or 6
	camera.FieldOfView = args.Fov or 70
	local current: CFrame? = nil
	return run(args.Duration or 1e6, function(_, dt)
		local r = root()
		if not r then return end
		local basis = CFrame.new(r.Position) * (r.CFrame - r.CFrame.Position)
		local want = CFrame.lookAt((basis * CFrame.new(offset)).Position, (basis * CFrame.new(0, args.LookHeight or 2, -lookAhead)).Position)
		current = if current then current:Lerp(want, math.clamp(dt * smooth, 0, 1)) else want
		camera.CFrame = current
	end)
end

function commands.fixed(args)
	local cf = args.CFrame or CFrame.lookAt(args.Pos, args.Look)
	return run(1e6, function()
		camera.CFrame = cf
		camera.FieldOfView = args.Fov or 70
	end)
end

function commands.release()
	stop()
	camera.CameraType = Enum.CameraType.Custom
	camera.FieldOfView = 70
	return true
end

-- Walks (or sprints) the Master to a point. The game's input controller calls Humanoid:Move(zero) every render
-- step, so the move is re-applied right after the Input render priority, and WalkSpeed after MasterController.
local moveConn: RBXScriptConnection? = nil
local function stopMove()
	pcall(RunService.UnbindFromRenderStep, RunService, "TrailerMove")
	if moveConn then moveConn:Disconnect() moveConn = nil end
	local c = player.Character
	local hum = c and c:FindFirstChildOfClass("Humanoid")
	if hum then hum:Move(Vector3.zero) end
	player:SetAttribute("IsSprinting", false)
	if c then c:SetAttribute("IsSprinting", false) end
end

function commands.move(args)
	stopMove()
	local c = player.Character
	local hum = c and c:FindFirstChildOfClass("Humanoid")
	local r = root()
	if not hum or not r then return false end
	local speed = args.Speed or (if args.Sprint then 32 else 16)
	local points = args.Path or { args.To }
	local index = 1
	player:SetAttribute("IsSprinting", args.Sprint == true)
	c:SetAttribute("IsSprinting", args.Sprint == true)
	local remote = ReplicatedStorage:FindFirstChild("Remotes") and ReplicatedStorage.Remotes:FindFirstChild("CombatRemotes")
	local sprintRemote = remote and remote:FindFirstChild("SprintState")
	if sprintRemote then sprintRemote:FireServer(args.Sprint == true) end
	RunService:BindToRenderStep("TrailerMove", Enum.RenderPriority.Input.Value + 1, function()
		local target = points[index]
		if not target or not r.Parent then stopMove() return end
		local d = Vector3.new(target.X - r.Position.X, 0, target.Z - r.Position.Z)
		if d.Magnitude < (args.Tolerance or 2) then
			index += 1
			if not points[index] then stopMove() return end
			return
		end
		hum:Move(d.Unit, false)
	end)
	moveConn = RunService.Stepped:Connect(function()
		if hum.WalkSpeed ~= speed then hum.WalkSpeed = speed end
	end)
	return true
end

function commands.stop()
	stopMove()
	return true
end

-- Runs a ModuleScript (returning function(args)) inside this LocalScript's VM, so it sees the game's client _G.
function commands.run(args)
	local fn = require(args.Module)
	return fn(args.Args)
end

function commands.where()
	local r = root()
	return { Pos = r and r.Position, Look = r and r.CFrame.LookVector, Cam = camera.CFrame, Fov = camera.FieldOfView, Viewport = camera.ViewportSize }
end

game:GetService("UserInputService").MouseIconEnabled = false
pcall(function() StarterGui:SetCore("TopbarEnabled", false) end)

local bridge = ReplicatedStorage:FindFirstChild("TrailerClientBridge") or Instance.new("BindableFunction")
bridge.Name = "TrailerClientBridge"
bridge.Parent = ReplicatedStorage
bridge.OnInvoke = function(command: string, args: any)
	local fn = commands[command]
	if not fn then return { Ok = false, Error = "unknown command " .. tostring(command) } end
	local ok, result = pcall(fn, args)
	return { Ok = ok, Result = if ok then result else nil, Error = if ok then nil else tostring(result) }
end
print("[Trailer] client bridge ready")
