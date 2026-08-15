local MissionService = {}

local ServerConstants = require(script.Parent.ServerConstants)
local RemoteRateLimiter = require(script.Parent.RemoteRateLimiter)
local npc_folder = script.Parent.Npc
local NpcThreatService = require(npc_folder.NpcThreatService)
local NpcRegistry = require(npc_folder.NpcRegistry)
local PseudoSpawnService = require(script.Parent.PseudoSpawnService)

local active_mission = nil
local mission_status = nil
local mission_update_remote = nil
local resync_player = nil
local mission_start_limiter = RemoteRateLimiter.New(
	ServerConstants.MISSION_START_REMOTE_RATE,
	ServerConstants.MISSION_START_REMOTE_BURST
)

local function is_dead(npc)
	local humanoid = npc:FindFirstChildWhichIsA("Humanoid")

	return not humanoid or humanoid.Health <= 0
end

local function is_restrained(npc)
	return NpcThreatService.GetState(npc) == "restrained"
end

local function scan(mission)
	local status = {
		map_id = mission.map_id,
		complete = false,
		npcs_total = 0,
		civilians_total = 0,
		civilians_restrained = 0,
		terrorists_total = 0,
		terrorists_killed = 0,
	}

	for _, npc in NpcRegistry.GetByMap(mission.map_id) do
		status.npcs_total += 1
		if NpcRegistry.IsEnemy(npc) then
			status.terrorists_total += 1
			if is_dead(npc) then
				status.terrorists_killed += 1
			end
		else
			status.civilians_total += 1
			if is_restrained(npc) then
				status.civilians_restrained += 1
			end
		end
	end

	status.complete = status.npcs_total > 0
		and status.civilians_restrained == status.civilians_total
		and status.terrorists_killed == status.terrorists_total

	return status
end

local function set_status(status)
	mission_status = status
end

local function broadcast(state, status)
	mission_update_remote:FireAllClients(state, status or mission_status or {})
end

local function check_completion()
	while true do
		task.wait(ServerConstants.MISSION_CHECK_INTERVAL)

		local mission = active_mission

		if mission and not mission.complete then
			local status = scan(mission)

			set_status(status)

			if status.complete then
				mission.complete = true
				broadcast("completed", status)
			end
		end
	end
end

function MissionService.Start(map_id, player)
	local teleported = false

	if player then
		teleported = PseudoSpawnService.TeleportPlayer(player)
		if teleported then
			resync_player(player)
		end
	end

	local resolved_map_id = type(map_id) == "string" and map_id ~= "" and map_id or ServerConstants.DEFAULT_MAP_ID
	
	active_mission = {
		map_id = resolved_map_id,
		complete = false,
		started_at = os.clock(),
		started_by = player,
	}
	mission_status = {
		map_id = resolved_map_id,
		complete = false,
		pvp = true,
		teleported = teleported,
	}

	return mission_status
end

function MissionService.GetStatus()
	if active_mission then
		set_status(scan(active_mission))
	end

	return mission_status
end

function MissionService.Setup(mission_start_remote, update_remote, resync)
	mission_update_remote = update_remote
	resync_player = resync
	mission_start_remote.OnServerInvoke = function(player, map_id)
		if not RemoteRateLimiter.Allow(mission_start_limiter, player) then
			return mission_status
		end
		return MissionService.Start(map_id, player)
	end
	task.spawn(check_completion)
end

return MissionService
