--!strict
-- ReplicatedStorage/Shared/Config/AnnouncementConfig.luau
-- The "What's next?" board and the one-time update alert (GDD §4.8.1). Everything a designer edits lives in these
-- keys, and none of them needs a code change or a republish:
--
-- * Live: Creator Hub > your experience > Configs. Add a key with one of the names below (same type as its
--   Default) and publish it. Running servers pick it up within moments (ServerScriptService/Core/AnnouncementService
--   reads ConfigService), every board updates, and a new UpdateId sends the alert again.
-- * Studio preview: start a playtest, select ReplicatedStorage (server view) and edit the `Announce_*` attributes in
--   the Properties panel. Boards and the alert react straight away. The change is lost when the playtest stops.
-- * Defaults: the values below, used whenever a key is not set in Configs (and offline in Studio).
--
-- Bump UpdateId whenever the announcement changes enough that returning players should see the alert again.

export type Spec = {
	Default: string | boolean,
	MaxLength: number?, -- strings only: longer values are cut
	Scope: "Global",
	Note: string,
}

local AnnouncementConfig = {}

AnnouncementConfig.NAME = "AnnouncementConfig"

AnnouncementConfig.Keys = table.freeze({
	-- The board. Visible = false hides every "What's next?" board (the Community board stays).
	Announce_Visible = table.freeze({ Default = true, Scope = "Global", Note = "Show the What's next? boards" }),
	Announce_UpdateId = table.freeze({ Default = "2026-12-a", MaxLength = 40, Scope = "Global", Note = "Change it to send the alert again" }),
	Announce_Headline = table.freeze({ Default = "More adventures are coming!", MaxLength = 48, Scope = "Global", Note = "Board headline" }),
	-- Two or three short lines, separated by "|". Extra lines are ignored.
	Announce_Features = table.freeze({
		Default = "New biomes higher up the Tower|More heroes to summon|Fresh weapons at the Forge",
		MaxLength = 160,
		Scope = "Global",
		Note = "Upcoming features, separated by |",
	}),
	Announce_Window = table.freeze({ Default = "", MaxLength = 32, Scope = "Global", Note = "Optional release window, e.g. Mid-December" }),
	-- The alert: an announcement window, shown once per UpdateId to each returning Master right after the Welcome Back
	-- window (Settings > Server News off skips it). It shows the banner image, the alert headline, the body text, the
	-- features and the release window.
	Announce_AlertEnabled = table.freeze({ Default = true, Scope = "Global", Note = "Show the one-time announcement window" }),
	Announce_AlertHeadline = table.freeze({ Default = "", MaxLength = 48, Scope = "Global", Note = "Window title; empty uses the board headline" }),
	Announce_AlertDetail = table.freeze({ Default = "", MaxLength = 240, Scope = "Global", Note = "Window body text, a sentence or two; optional" }),
	-- An Image asset id (not a Decal id): "rbxassetid://123", "123" or an asset URL. Empty draws the built-in banner.
	Announce_BannerImage = table.freeze({ Default = "", MaxLength = 80, Scope = "Global", Note = "Banner image asset id; empty uses the drawn banner" }),
} :: { [string]: Spec })

-- AnnouncementService mirrors every key to ReplicatedStorage attributes under the key's own name.
function AnnouncementConfig.AttributeName(key: string): string
	return key
end

-- The shared tuning reader copies player keys to player attributes; announcements have none.
AnnouncementConfig.ClientKeys = table.freeze({} :: { string })

function AnnouncementConfig.Default(key: string): any
	local spec = AnnouncementConfig.Keys[key]
	assert(spec, "Unknown AnnouncementConfig key " .. tostring(key))
	return spec.Default
end

local function trim(s: string): string
	return (string.gsub(s, "^%s*(.-)%s*$", "%1"))
end

-- A raw config value made safe: the wrong type gives the default; strings are trimmed and cut to MaxLength. The second
-- result is false when the raw value was present but rejected, so the caller can warn once.
function AnnouncementConfig.Sanitize(key: string, raw: any): (any, boolean)
	local spec = AnnouncementConfig.Keys[key]
	assert(spec, "Unknown AnnouncementConfig key " .. tostring(key))
	if raw == nil then
		return spec.Default, true
	end
	if type(raw) ~= type(spec.Default) then
		return spec.Default, false
	end
	if type(raw) == "string" then
		local clean = trim(raw)
		local length = utf8.len(clean)
		if length == nil then
			return spec.Default, false -- not valid UTF-8
		end
		if spec.MaxLength and length > spec.MaxLength then
			clean = string.sub(clean, 1, utf8.offset(clean, spec.MaxLength + 1) - 1)
		end
		return clean, true
	end
	return raw, true
end

-- The live value on either side: the attribute AnnouncementService mirrored onto `holder` (ReplicatedStorage by
-- default), sanitized, or the default before it has loaded.
function AnnouncementConfig.Read(key: string, holder: Instance?): any
	local target: Instance = holder or game:GetService("ReplicatedStorage")
	local value = AnnouncementConfig.Sanitize(key, target:GetAttribute(AnnouncementConfig.AttributeName(key)))
	return value
end

return table.freeze(AnnouncementConfig)
