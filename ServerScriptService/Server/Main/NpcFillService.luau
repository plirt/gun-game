local NpcFillService = {}

local NpcAgentService = require(script.Parent.Npc.NpcAgentService)
local NpcRagdollService = require(script.Parent.Npc.NpcRagdollService)
local NpcRegistry = require(script.Parent.Npc.NpcRegistry)
local NpcSpawnController = require(script.Parent.Npc.NpcSpawnController)
local NpcThreatService = require(script.Parent.Npc.NpcThreatService)

local DEFAULT_MAP_ID = "Default"
local TARGET_COMBATANT_COUNT = 5
local NPC_RESPAWN_SECONDS = 4
local NPC_RESPAWN_INTERVAL = 0.5

local round_active = false
local active_map_id = DEFAULT_MAP_ID
local pending_respawns = 0
local respawn_worker_running = false
local runtime_context

local function get_desired_npc_count()
	return math.max(TARGET_COMBATANT_COUNT - #runtime_context.Players:GetPlayers(), 0)
end

function NpcFillService.RefreshRound(max_spawn_count: number?)
	if not round_active then
		return
	end
	local desired_count = get_desired_npc_count()
	NpcSpawnController.Trim(desired_count)
	NpcSpawnController.Ensure(runtime_context.ReplicatedStorage, active_map_id, desired_count, max_spawn_count)
end

function NpcFillService.StartRound(map_id: string?): string
	active_map_id = map_id or DEFAULT_MAP_ID
	round_active = true
	pending_respawns = 0
	NpcSpawnController.Clear()
	return NpcSpawnController.Ensure(runtime_context.ReplicatedStorage, active_map_id, get_desired_npc_count())
end

local function start_respawn_worker()
	if respawn_worker_running then
		return
	end
	respawn_worker_running = true
	task.spawn(function()
		while round_active and pending_respawns > 0 do
			pending_respawns -= 1
			NpcFillService.RefreshRound(1)
			if pending_respawns > 0 then
				task.wait(NPC_RESPAWN_INTERVAL)
			end
		end
		respawn_worker_running = false
		if round_active and pending_respawns > 0 then
			start_respawn_worker()
		end
	end)
end

function NpcFillService.QueueRespawn(npc: Model)
	if not NpcRegistry.IsManaged(npc) then
		return
	end
	task.delay(NPC_RESPAWN_SECONDS, function()
		if NpcRegistry.IsManaged(npc) then
			NpcRegistry.Remove(npc)
		end
		if not round_active then
			return
		end
		pending_respawns += 1
		start_respawn_worker()
	end)
end

function NpcFillService.EndRound()
	round_active = false
	pending_respawns = 0
	NpcSpawnController.Clear()
end

function NpcFillService.Setup(npc_runtime)
	runtime_context = npc_runtime
	NpcRegistry.Start()
	NpcThreatService.Setup(npc_runtime)
	NpcRagdollService.Setup(npc_runtime)
	NpcAgentService.Setup(npc_runtime)
	npc_runtime.Players.PlayerAdded:Connect(function()
		task.defer(NpcFillService.RefreshRound)
	end)
	npc_runtime.Players.PlayerRemoving:Connect(function()
		task.delay(0.1, NpcFillService.RefreshRound)
	end)
end

return NpcFillService
