local NpcFillService = {}

local NpcAgentService = require(script.Parent.Npc.NpcAgentService)
local NpcRagdollService = require(script.Parent.Npc.NpcRagdollService)
local npc_spawn_controller = require(script.Parent.Npc.NpcSpawnController)
local NpcThreatService = require(script.Parent.Npc.NpcThreatService)

local DEFAULT_MAP_ID = "Default"
local TARGET_COMBATANT_COUNT = 5
local NPC_RESPAWN_SECONDS = 4
local NPC_RESPAWN_INTERVAL = 0.5
local round_active = false
local pending_respawns = 0
local respawn_worker_running = false

local function get_npcs_folder()
	local npcs = workspace:FindFirstChild("Npcs")

	if npcs and npcs:IsA("Folder") then
		return npcs
	end

	npcs = Instance.new("Folder")
	npcs.Name = "Npcs"
	npcs.Parent = workspace

	return npcs
end

local function get_desired_npc_count(ctx)
	return math.max(TARGET_COMBATANT_COUNT - #ctx.Players:GetPlayers(), 0)
end

function NpcFillService.refresh_round(ctx, max_spawn_count)
	if not round_active then
		return
	end
	local npcs_folder = get_npcs_folder()
	local desired_count = get_desired_npc_count(ctx)
	npc_spawn_controller.trim(npcs_folder, desired_count)
	npc_spawn_controller.ensure(ctx, npcs_folder, desired_count, max_spawn_count)
end

function NpcFillService.start_round(ctx, map_id)
	local npcs_folder = get_npcs_folder()
	local resolved_map_id = map_id or DEFAULT_MAP_ID
	ctx.active_map_id = resolved_map_id
	round_active = true
	pending_respawns = 0
	npc_spawn_controller.clear(npcs_folder)
	local active_map_id = npc_spawn_controller.start(ctx, npcs_folder, resolved_map_id, get_desired_npc_count(ctx))
	return active_map_id
end

local function start_respawn_worker(ctx)
	if respawn_worker_running then
		return
	end
	respawn_worker_running = true
	task.spawn(function()
		while round_active and pending_respawns > 0 do
			pending_respawns -= 1
			NpcFillService.refresh_round(ctx, 1)
			if pending_respawns > 0 then
				task.wait(NPC_RESPAWN_INTERVAL)
			end
		end
		respawn_worker_running = false
		if round_active and pending_respawns > 0 then
			start_respawn_worker(ctx)
		end
	end)
end

function NpcFillService.queue_respawn(ctx, npc)
	if not npc_spawn_controller.is_generated(npc) then
		return
	end
	task.delay(NPC_RESPAWN_SECONDS, function()
		if npc.Parent then
			npc:Destroy()
		end
		if not round_active then
			return
		end
		pending_respawns += 1
		start_respawn_worker(ctx)
	end)
end

function NpcFillService.end_round(ctx)
	round_active = false
	pending_respawns = 0
	local npcs_folder = get_npcs_folder()
	npc_spawn_controller.clear(npcs_folder)
end

function NpcFillService.setup(ctx)
	get_npcs_folder()

	NpcThreatService.setup(ctx)
	NpcAgentService.setup(ctx)
	NpcRagdollService.setup(ctx)
	ctx.Players.PlayerAdded:Connect(function()
		task.defer(NpcFillService.refresh_round, ctx)
	end)
	ctx.Players.PlayerRemoving:Connect(function()
		task.delay(0.1, NpcFillService.refresh_round, ctx)
	end)
end

return NpcFillService