--!strict
-- ReplicatedStorage/Assets/MeshBakeSource.luau
-- Loads full Blender bake shards (packed vertex/index buffers) from ServerStorage.MeshBake.
--
-- The shards in ReplicatedStorage.Assets.{HubPath,Runesmith,Leaderboard,GildedAnvil}Meshes carry only runtime
-- metadata, so they cost clients a few KB instead of ~2.2 MB on join. Every runtime build uses the uploaded
-- MeshIds; the buffers are only needed by the Studio rebake path (the hydrators' edit-mode branch) and by
-- server-side fallbacks when an uploaded mesh fails to load. Clients cannot see ServerStorage, so Load returns
-- nil there. Bake shards list their parts in the same order as the slim shards (tools/mesh_bake_split.py).

local MeshBakeSource = {}

local cache: { [string]: any } = {}

-- Returns the required bake shard ServerStorage.MeshBake.<folderName>.<shardName>, or nil when it is not
-- reachable (on a client, or a place without the bake folder).
function MeshBakeSource.Load(folderName: string, shardName: string): any?
	local key = folderName .. "/" .. shardName
	local hit = cache[key]
	if hit ~= nil then
		return hit
	end
	local result: any = nil
	local okService, serverStorage = pcall(function(): any
		return game:GetService("ServerStorage")
	end)
	local root = if okService and serverStorage then serverStorage:FindFirstChild("MeshBake") else nil
	local folder = root and root:FindFirstChild(folderName)
	local module = folder and folder:FindFirstChild(shardName)
	if module then
		local okRequire, data = pcall(require, module :: any)
		if okRequire then
			result = data
		else
			warn(`[MeshBakeSource] Could not load bake shard {key}: {data}`)
		end
	end
	-- Only cache hits: in Studio the bake folder can appear after a Rojo sync.
	if result ~= nil then
		cache[key] = result
	end
	return result
end

-- Part `index` of a bake shard (the bake and slim shards share part order), or nil.
function MeshBakeSource.Part(folderName: string, shardName: string, index: number): any?
	local list = MeshBakeSource.Load(folderName, shardName)
	return if type(list) == "table" then list[index] else nil
end

return MeshBakeSource
