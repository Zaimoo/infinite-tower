--!strict
-- StarterPlayerScripts/UI/ArrivalCamera.client.luau
-- One-time camera yaw alignment on successful fast travel (hub-polish Step 2).
-- Reads the character's server-oriented LookVector after TeleportRequest succeeds (zero hardcoded
-- landmark coordinates, so hub layout changes stay automatically aligned), preserves zoom and
-- clamped pitch, yields immediately to manual camera input, and respects first-person, shift-lock,
-- scripted cameras, and Reduced Motion.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ArrivalCameraMath = require(Shared:WaitForChild("Util"):WaitForChild("ArrivalCameraMath"))
local UIFeel = require(script.Parent:WaitForChild("UIFeel"))

local LocalPlayer = Players.LocalPlayer
local BIND_NAME = "ArrivalCameraAlign"
local ALIGN_DURATION = 0.38

local activeToken = 0
local isAligning = false

local function cancelAlignment()
	if not isAligning then
		return
	end
	isAligning = false
	activeToken += 1
	pcall(function()
		RunService:UnbindFromRenderStep(BIND_NAME)
	end)
end

-- Yield immediately on any deliberate manual camera control.
UserInputService.InputBegan:Connect(function(input: InputObject)
	if not isAligning then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseButton2
		or input.KeyCode == Enum.KeyCode.Left
		or input.KeyCode == Enum.KeyCode.Right
		or input.KeyCode == Enum.KeyCode.I
		or input.KeyCode == Enum.KeyCode.O
	then
		cancelAlignment()
	end
end)

UserInputService.InputChanged:Connect(function(input: InputObject)
	if not isAligning then
		return
	end
	local t = input.UserInputType
	if t == Enum.UserInputType.MouseWheel then
		cancelAlignment()
	elseif t == Enum.UserInputType.Touch and input.Delta.Magnitude > 2 then
		cancelAlignment()
	elseif t == Enum.UserInputType.MouseMovement and (UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) or UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter) then
		cancelAlignment()
	elseif input.KeyCode == Enum.KeyCode.Thumbstick2 and input.Position.Magnitude > 0.15 then
		cancelAlignment()
	end
end)

LocalPlayer.CharacterRemoving:Connect(cancelAlignment)

local function subjectPosition(char: Model): Vector3?
	local head = char:FindFirstChild("Head") :: BasePart?
	if head then
		return head.Position
	end
	local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if hrp then
		return hrp.Position + Vector3.new(0, 1.5, 0)
	end
	return nil
end

local function beginAlign(lookAtWorld: Vector3?)
	cancelAlignment()
	local char = LocalPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local cam = Workspace.CurrentCamera
	if not char or not hrp or not cam then
		return
	end
	if (_G :: any).IsViewingSquad and (_G :: any).IsViewingSquad() then
		return
	end

	local subject = subjectPosition(char)
	if not subject then
		return
	end
	local target = lookAtWorld or (subject + hrp.CFrame.LookVector * 40)
	local dist = (cam.CFrame.Position - subject).Magnitude
	local flatDist = Vector3.new(target.X - subject.X, 0, target.Z - subject.Z).Magnitude

	if not ArrivalCameraMath.ShouldAlign({
		CameraType = cam.CameraType.Name,
		Distance = dist,
		LockedFirstPerson = LocalPlayer.CameraMode == Enum.CameraMode.LockFirstPerson,
		MouseLocked = UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter,
		FlatTargetDistance = flatDist,
	}) then
		return
	end

	local plan = ArrivalCameraMath.ComputePlan(cam.CFrame.Position, subject, target)
	if not plan then
		return
	end

	if UIFeel.ReducedMotion() then
		local ox, oy, oz = ArrivalCameraMath.SampleOffset(plan, 1.0)
		cam.CFrame = CFrame.lookAt(subject + Vector3.new(ox, oy, oz), subject)
		return
	end

	activeToken += 1
	local token = activeToken
	local startedAt = os.clock()
	isAligning = true

	RunService:BindToRenderStep(BIND_NAME, Enum.RenderPriority.Camera.Value + 2, function()
		if token ~= activeToken or not isAligning then
			cancelAlignment()
			return
		end
		local liveChar = LocalPlayer.Character
		local liveCam = Workspace.CurrentCamera
		local liveSubject = if liveChar then subjectPosition(liveChar) else nil
		if not liveCam or not liveSubject or liveCam.CameraType ~= Enum.CameraType.Custom then
			cancelAlignment()
			return
		end
		if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter
			or LocalPlayer.CameraMode == Enum.CameraMode.LockFirstPerson
			or ((_G :: any).IsViewingSquad and (_G :: any).IsViewingSquad())
		then
			cancelAlignment()
			return
		end

		local raw = math.clamp((os.clock() - startedAt) / ALIGN_DURATION, 0, 1)
		local eased = 1 - (1 - raw) ^ 3
		local ox, oy, oz = ArrivalCameraMath.SampleOffset(plan, eased)
		liveCam.CFrame = CFrame.lookAt(liveSubject + Vector3.new(ox, oy, oz), liveSubject)

		if raw >= 1 then
			cancelAlignment()
		end
	end)
end

-- Listen to successful fast travel replies from PlotManager.
task.spawn(function()
	local remotes = ReplicatedStorage:WaitForChild("Remotes", 30)
	local teleport = remotes and remotes:WaitForChild("TeleportRequest", 30)
	if not (teleport and teleport:IsA("RemoteEvent")) then
		return
	end
	teleport.OnClientEvent:Connect(function(resp: any)
		if type(resp) ~= "table" or resp.Status ~= "OK" then
			return
		end
		local char = LocalPlayer.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		local startPos = if hrp then hrp.Position else nil
		local explicitLook = if typeof(resp.LookAt) == "Vector3" then resp.LookAt else nil
		task.spawn(function()
			-- Wait briefly for the server's PivotTo to replicate onto the local character.
			local deadline = os.clock() + 0.45
			if startPos then
				while os.clock() < deadline do
					local curChar = LocalPlayer.Character
					local curHrp = curChar and curChar:FindFirstChild("HumanoidRootPart") :: BasePart?
					if curHrp and (curHrp.Position - startPos).Magnitude > 6 then
						break
					end
					task.wait(0.03)
				end
			end
			-- Give one render frame for the default CameraModule to track the new position first.
			RunService.RenderStepped:Wait()
			beginAlign(explicitLook)
		end)
	end)
end)
