--!strict
-- StarterPlayerScripts/UI/CeremonyClient.luau
-- Client glue for the Ceremony setting (docs/summon-ceremony-plan.md PR 2, GDD §4.1.1): reads each system's level,
-- changes it from outside the Settings window (the summon-screen chip, the skip-streak toast), works out whether the
-- moment forces Quick (D6: a tower fight, a bounty or a duel) and counts consecutive skips per system.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CeremonyRules = require(Shared:WaitForChild("Util"):WaitForChild("CeremonyRules"))

local LocalPlayer = Players.LocalPlayer
local Kit = require(script.Parent:WaitForChild("Kit"))

local CeremonyClient = {}

export type System = "Summons" | "Pit" | "Forge"

local LABELS = { FULL = "Full", NEW = "New only", QUICK = "Quick" }
local SYSTEM_NAMES = { Summons = "summon", Pit = "Pit ritual", Forge = "forge" }
local skipStreak: { [string]: number } = {}

local function profileSettings(): any
	local prof = (_G :: any).CurrentProfile
	return if type(prof) == "table" and type(prof.Settings) == "table" then prof.Settings else nil
end

function CeremonyClient.Level(system: System): CeremonyRules.Level
	local key = "Ceremony" .. system
	local attr = LocalPlayer:GetAttribute("Settings_" .. key)
	if attr ~= nil then
		return CeremonyRules.NormalizeLevel(attr)
	end
	local settings = profileSettings()
	return CeremonyRules.NormalizeLevel(settings and settings[key])
end

function CeremonyClient.Label(level: string): string
	return LABELS[level] or "New only"
end

-- Applies and saves one setting through the Settings app when it is mounted, else just the attribute (the next
-- Settings save carries it; the server sanitises every field).
local function setSetting(key: string, value: any)
	LocalPlayer:SetAttribute("Settings_" .. key, value)
	local apply = (_G :: any).ApplySettingFromOutside
	if type(apply) == "function" then
		apply(key, value)
	end
end

function CeremonyClient.SetLevel(system: System, level: CeremonyRules.Level)
	setSetting("Ceremony" .. system, CeremonyRules.NormalizeLevel(level))
end

function CeremonyClient.Cycle(system: System): CeremonyRules.Level
	local nextLevel = CeremonyRules.NextLevel(CeremonyClient.Level(system))
	CeremonyClient.SetLevel(system, nextLevel)
	return nextLevel
end

-- D6: never take the 3D camera during a fight, a bounty or a duel.
function CeremonyClient.Context(): CeremonyRules.Context
	local character = LocalPlayer.Character
	local floorId = character and character:GetAttribute("TowerFloorId")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local duel = (_G :: any).IsDuelActive
	return {
		InEncounter = type(floorId) == "number" and floorId > 0,
		CarryingBounty = root ~= nil and root:FindFirstChild("BountyPrompt") ~= nil,
		InDuel = type(duel) == "function" and duel() == true,
	}
end

function CeremonyClient.ForcesQuick(): boolean
	return CeremonyRules.ContextForcesQuick(CeremonyClient.Context())
end

-- Records whether the player skipped this system's cinematic. After CeremonyRules.SKIP_STREAK_HINT skips in a row,
-- one toast offers Quick, then the hint never shows again (CeremonyHintShown).
function CeremonyClient.NoteSkip(system: System, skipped: boolean)
	local hintShown = LocalPlayer:GetAttribute("Settings_CeremonyHintShown") == true
		or (profileSettings() ~= nil and profileSettings().CeremonyHintShown == true)
	local streak, offer = CeremonyRules.NoteSkip(skipStreak[system], skipped, CeremonyClient.Level(system), hintShown)
	skipStreak[system] = streak
	if not offer then
		return
	end
	skipStreak[system] = 0
	setSetting("CeremonyHintShown", true)
	-- Switch now (the toast says how to undo it): the player has shown they want the short version.
	CeremonyClient.SetLevel(system, "QUICK")
	Kit.Notify.Push("info", string.format("Ceremony set to Quick|%s results still show in full · change it in Settings > Graphics",
		SYSTEM_NAMES[system] or "These"))
end

return CeremonyClient
