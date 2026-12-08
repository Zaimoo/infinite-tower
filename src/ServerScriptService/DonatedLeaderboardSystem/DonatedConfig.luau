--!strict
local RunService = game:GetService("RunService")

local Config = {}

Config.IS_STUDIO = RunService:IsStudio()
Config.DS_SCOPE  = if Config.IS_STUDIO then "STUDIO" else "PROD"

Config.DS_ORDERED_NAME = "RobuxDonatedTotals_V2"
Config.DS_MAIN_NAME    = "RobuxDonatedData_V2"

Config.SAVE_INTERVAL = 60
-- Board refresh cadence lives in LeaderboardRules.REFRESH_INTERVAL (shared by all three boards).

Config.MAX_BOARD_ROWS = 100

Config.Paths = {
	ScreenDonatedPart = { "AvxsedDonatedWS", "ScreenDonated" },
}

Config.Admin = {
	AdminUserIds = {
		[118832016] = true, -- AwesomePunkbro (Owner)
	},
	RefreshCooldown = 5,
}

return Config
