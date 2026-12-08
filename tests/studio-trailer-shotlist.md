# Trailer shot list (Studio playtest)

Helpers: `tests/studio-trailer-server.luau` (Script → `ServerStorage.TrailerServerBridge`) and
`tests/studio-trailer-client.luau` (LocalScript → `ReplicatedStorage.TrailerClientBridge`). Copy both into
`src/ReplicatedStorage/ZzScratch/` (Rojo-synced, git-excluded) before starting the playtest, then install them from
`execute_luau` (Server / Client) and call `snapshot` then `squad` on the server bridge. The snapshot keeps every
trailer grant out of the Studio save.

Before each shot: client `hud {Show=false}`, `SetModalFocusMode(false)`, and disable Lighting `ModalFocusBlur` /
`ModalFocusColorCorrection` (they get left on when GUIs are hidden).

## Locations (hub, plot 1)

| What | Position |
| --- | --- |
| Central Crimson Tower | (0, 15, 0); gate faces -Z |
| Tower arrival pad | (0, 15, -325) |
| Commons centre | (0, 9, -661) |
| Hook shot master | (0, 15, -540) facing +Z, camera (4, 18, -556) looking up at the gate |
| Plot 1 | (-280, -10, -468) |
| Forge anvil | (-201, 16.6, -460.7); master at (-198.5, 15.5, -464.5) |
| Forge pedestals | around (-214, 18, -447) |
| Forge camera | (-199, 24, -484) looking at (-209, 17, -453), FOV 50 |
| Summoning building | (-184.6, 13, -473) (camera must stay out of it) |
| Pit / Synthesis / Promotion | (-242.5, 12.5, -552) |
| Guard Post | (-311.8, 12.5, -428) |
| Plaza fountain | (-240, 12, -493) |
| Raid portal | (101, 28, -746) |

Forge reroll from the server: `_G.ForgeRollService.OnPedestalUnlocked(p)` once after `squad`, then
`_G.ForgeRollService.Reroll(p)` (or press F within 28 studs of the anvil).

Tower floor origins: X = 12000 + ((id-1) % 10) * 2400, Z = 12000 + floor((id-1) / 10) * 2400, Y = 1000.
