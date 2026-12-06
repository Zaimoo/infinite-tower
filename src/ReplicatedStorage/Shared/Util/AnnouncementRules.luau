--!strict
-- ReplicatedStorage/Shared/Util/AnnouncementRules.luau
-- Pure rules for the "What's next?" board and the one-time update alert (GDD §4.8.1). The words come from
-- AnnouncementConfig (designer-authored experience configs), never from players, so nothing needs text filtering.

local AnnouncementConfig = require(game:GetService("ReplicatedStorage").Shared.Config.AnnouncementConfig)

local AnnouncementRules = {}

AnnouncementRules.MAX_FEATURES = 3
AnnouncementRules.MAX_UPDATE_ID = 40
-- Seconds after a Master's save loads before their alert goes out. The client then holds the window until the
-- loading screen and the Welcome Back window are gone.
AnnouncementRules.ALERT_DELAY = 5

export type Announcement = {
	Visible: boolean,
	UpdateId: string,
	Headline: string,
	Features: { string },
	Window: string,
	AlertEnabled: boolean,
	AlertHeadline: string,
	AlertDetail: string,
	BannerImage: string, -- "rbxassetid://<id>" or ""
}

-- "a|b||c|d" -> { "a", "b", "c" }: trimmed, blanks dropped, at most MAX_FEATURES.
function AnnouncementRules.SplitFeatures(raw: string): { string }
	local out = {}
	for part in string.gmatch(raw, "[^|\n]+") do
		local line = string.gsub(part, "^%s*(.-)%s*$", "%1")
		if line ~= "" then
			table.insert(out, line)
			if #out >= AnnouncementRules.MAX_FEATURES then break end
		end
	end
	return out
end

-- An image id in any common form -> "rbxassetid://<id>", or "" when it isn't one.
function AnnouncementRules.BannerImage(raw: string): string
	local id = string.match(raw, "^rbxassetid://(%d+)$") or string.match(raw, "^(%d+)$")
		or string.match(raw, "^https?://www%.roblox%.com/asset/%?id=(%d+)$")
	return if id then "rbxassetid://" .. id else ""
end

-- The current announcement. `read(key)` returns a sanitized AnnouncementConfig value (AnnouncementConfig.Read on
-- either side; tests pass their own).
function AnnouncementRules.Current(read: ((key: string) -> any)?): Announcement
	local get = read or function(key: string): any
		return AnnouncementConfig.Read(key)
	end
	return {
		Visible = get("Announce_Visible") == true,
		UpdateId = tostring(get("Announce_UpdateId") or ""),
		Headline = tostring(get("Announce_Headline") or ""),
		Features = AnnouncementRules.SplitFeatures(tostring(get("Announce_Features") or "")),
		Window = tostring(get("Announce_Window") or ""),
		AlertEnabled = get("Announce_AlertEnabled") == true,
		AlertHeadline = tostring(get("Announce_AlertHeadline") or ""),
		AlertDetail = tostring(get("Announce_AlertDetail") or ""),
		BannerImage = AnnouncementRules.BannerImage(tostring(get("Announce_BannerImage") or "")),
	}
end

-- The board's lines, top to bottom: headline, bullets, then the window line when one is set.
function AnnouncementRules.BoardLines(a: Announcement): (string, { string }, string?)
	local window = if a.Window ~= "" then "Coming " .. a.Window else nil
	return a.Headline, a.Features, window
end

-- The alert's headline and detail (NewsRules.Format reads them back for kind UPDATE).
function AnnouncementRules.AlertText(a: Announcement): (string, string)
	local headline = if a.AlertHeadline ~= "" then a.AlertHeadline
		elseif a.Headline ~= "" then "What's next: " .. a.Headline
		else "What's next"
	local detail = a.AlertDetail
	if detail == "" then
		detail = table.concat(a.Features, " · ")
		if a.Window ~= "" then
			detail = if detail ~= "" then detail .. " · " .. a.Window else a.Window
		end
	end
	return headline, detail
end

-- True when this Master should get the alert now: it is on, has an id they have not seen, and they are past the
-- first-session guide (`eligible`).
function AnnouncementRules.AlertDue(a: Announcement, lastSeenId: any, eligible: boolean): boolean
	if not a.AlertEnabled or a.UpdateId == "" or not eligible then return false end
	return lastSeenId ~= a.UpdateId
end

-- A client's "I saw it" is accepted only for the id that is live now.
function AnnouncementRules.ValidSeen(a: Announcement, id: any): boolean
	return type(id) == "string" and #id <= AnnouncementRules.MAX_UPDATE_ID and id ~= "" and id == a.UpdateId
end

-- A returning Master is past the first-session guide: Floor 1 cleared, or the guide is off for them.
function AnnouncementRules.Eligible(profile: any): boolean
	if type(profile) ~= "table" then return false end
	if (tonumber(profile.HighestClearedFloor) or 0) >= 1 then return true end
	local guide = type(profile.Onboarding) == "table" and profile.Onboarding.Guide
	return type(guide) == "table" and guide.Enabled == false
end

-- The window's title: the alert headline, else the board headline.
function AnnouncementRules.WindowTitle(a: Announcement): string
	return if a.AlertHeadline ~= "" then a.AlertHeadline elseif a.Headline ~= "" then a.Headline else "What's next"
end

-- The NewsFeed payload for the alert. Headline/Detail are the one-line form (NewsRules.Format); the rest is the
-- announcement window's content.
function AnnouncementRules.AlertItem(a: Announcement): { [string]: any }
	local headline, detail = AnnouncementRules.AlertText(a)
	local window = if a.Window ~= "" then "Coming " .. a.Window else ""
	return {
		Kind = "UPDATE", UpdateId = a.UpdateId, Headline = headline, Detail = detail,
		Title = AnnouncementRules.WindowTitle(a), Body = a.AlertDetail, Features = table.clone(a.Features),
		Window = window, BannerImage = a.BannerImage,
	}
end

return table.freeze(AnnouncementRules)
