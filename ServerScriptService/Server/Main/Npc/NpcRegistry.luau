local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local NpcCollection = require(ReplicatedStorage.Modules.Shared.NpcCollection)
local NpcValues = require(script.Parent.NpcValues)

local NpcRegistry = {}

export type NpcRecord = {
	map_id: string,
	npc_id: string,
	npc_type: string,
}

local NPC_FOLDER_NAME = "Npcs"
local records: { [Model]: NpcRecord } = {}
local cleanup_connections: { [Model]: RBXScriptConnection } = {}
local npc_added = Instance.new("BindableEvent")
local npc_removed = Instance.new("BindableEvent")
local npc_folder: Folder

local function get_or_create_folder(): Folder
	local existing = Workspace:FindFirstChild(NPC_FOLDER_NAME)
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = NPC_FOLDER_NAME
	folder.Parent = Workspace
	return folder
end

local function read_record(npc: Model): NpcRecord
	return {
		map_id = NpcValues.ReadString(npc, "map_id", ""),
		npc_id = NpcValues.ReadString(npc, "npc_id", npc.Name),
		npc_type = string.lower(NpcValues.ReadString(npc, "npc_type", "default")),
	}
end

function NpcRegistry.Register(npc: Model)
	if records[npc] then
		return
	end
	assert(npc:IsA("Model"), "NpcRegistry only accepts Models")
	if npc.Parent ~= npc_folder then
		npc.Parent = npc_folder
	end
	records[npc] = read_record(npc)
	NpcCollection.Register(npc)
	cleanup_connections[npc] = npc.AncestryChanged:Connect(function()
		if not npc:IsDescendantOf(npc_folder) then
			NpcRegistry.Unregister(npc)
		end
	end)
	npc_added:Fire(npc)
end

function NpcRegistry.Unregister(npc: Model)
	if not records[npc] then
		return
	end
	records[npc] = nil
	NpcCollection.Unregister(npc)
	local connection = cleanup_connections[npc]
	if connection then
		connection:Disconnect()
		cleanup_connections[npc] = nil
	end
	npc_removed:Fire(npc)
end

function NpcRegistry.Remove(npc: Model)
	if not records[npc] then
		return
	end
	NpcRegistry.Unregister(npc)
	NpcValues.ClearMetadata(npc)
	npc:Destroy()
end

function NpcRegistry.GetAll(): { Model }
	local result = {}
	for npc in records do
		if npc:IsDescendantOf(npc_folder) then
			table.insert(result, npc)
		else
			NpcRegistry.Unregister(npc)
		end
	end
	return result
end

function NpcRegistry.GetByMap(map_id: string): { Model }
	local result = {}
	for npc, record in records do
		if record.map_id == map_id and npc:IsDescendantOf(npc_folder) then
			table.insert(result, npc)
		end
	end
	return result
end

function NpcRegistry.IsManaged(npc: Model): boolean
	return records[npc] ~= nil
end

function NpcRegistry.GetMapId(npc: Model): string?
	local record = records[npc]
	return record and record.map_id or nil
end

function NpcRegistry.GetType(npc: Model): string?
	local record = records[npc]
	return record and record.npc_type or nil
end

function NpcRegistry.IsEnemy(npc: Model): boolean
	local npc_type = NpcRegistry.GetType(npc)
	return npc_type == "terrorist" or npc_type == "default"
end

function NpcRegistry.SetTeam(npc: Model, team_id: string)
	assert(records[npc], "cannot assign a team to an unmanaged NPC")
	NpcValues.WriteString(npc, "team_id", team_id)
end

function NpcRegistry.ClearTeam(npc: Model)
	if records[npc] then
		NpcValues.Clear(npc, "team_id")
	end
end

function NpcRegistry.Clear(map_id: string?)
	for _, npc in NpcRegistry.GetAll() do
		if not map_id or NpcRegistry.GetMapId(npc) == map_id then
			NpcRegistry.Remove(npc)
		end
	end
end

function NpcRegistry.ObserveAdded(callback: (Model) -> ()): RBXScriptConnection
	for _, npc in NpcRegistry.GetAll() do
		task.defer(callback, npc)
	end
	return npc_added.Event:Connect(callback)
end

function NpcRegistry.ObserveRemoved(callback: (Model) -> ()): RBXScriptConnection
	return npc_removed.Event:Connect(callback)
end

function NpcRegistry.Start()
	npc_folder = get_or_create_folder()
	for _, child in npc_folder:GetChildren() do
		if child:IsA("Model") and NpcValues.ReadBool(child, "managed_npc", false) then
			NpcRegistry.Register(child)
		end
	end
end

return NpcRegistry
