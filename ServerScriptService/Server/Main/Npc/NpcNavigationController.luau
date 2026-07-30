local PathfindingService = game:GetService("PathfindingService")

local npc_navigation_controller = {}

local DESTINATION_CHANGE_DISTANCE = 7
local WAYPOINT_REACH_DISTANCE = 3
local ROUTE_REFRESH_INTERVAL = 1.1
local COMBAT_ROUTE_REFRESH_INTERVAL = 0.45
local FAILED_ROUTE_RETRY_INTERVAL = 0.35
local STUCK_CHECK_INTERVAL = 0.65
local STUCK_MOVEMENT_DISTANCE = 0.8
local STUCK_DESTINATION_DISTANCE = 5

local function disconnect_blocked(agent)
	if agent.navigation_blocked_connection then
		agent.navigation_blocked_connection:Disconnect()
		agent.navigation_blocked_connection = nil
	end
end

local function clear_route(agent)
	disconnect_blocked(agent)
	agent.navigation_path = nil
	agent.navigation_waypoints = nil
	agent.navigation_waypoint_index = nil
end

local function get_next_waypoint_index(agent, waypoints)
	for index, waypoint in waypoints do
		if (waypoint.Position - agent.root.Position).Magnitude > WAYPOINT_REACH_DISTANCE then
			return index
		end
	end
	return #waypoints
end

local function apply_route(agent, path, waypoints, destination, now, combat_movement)
	clear_route(agent)
	agent.navigation_path = path
	agent.navigation_waypoints = waypoints
	agent.navigation_waypoint_index = get_next_waypoint_index(agent, waypoints)
	agent.navigation_route_destination = destination
	agent.navigation_repath_at = now + (combat_movement and COMBAT_ROUTE_REFRESH_INTERVAL or ROUTE_REFRESH_INTERVAL)
	agent.navigation_blocked_connection = path.Blocked:Connect(function(blocked_index)
		local waypoint_index = agent.navigation_waypoint_index or 1
		if blocked_index >= waypoint_index then
			agent.navigation_repath_at = 0
		end
	end)
end

local function request_route(agent, destination, now, combat_movement)
	if agent.navigation_pending then
		return
	end
	agent.navigation_pending = true
	agent.navigation_version = (agent.navigation_version or 0) + 1
	local version = agent.navigation_version
	local start_position = agent.root.Position
	task.spawn(function()
		local path = PathfindingService:CreatePath({
			AgentRadius = 2,
			AgentHeight = 5,
			AgentCanJump = false,
			AgentCanClimb = false,
			WaypointSpacing = 5,
		})
		local computed = pcall(function()
			path:ComputeAsync(start_position, destination)
		end)
		if agent.navigation_version ~= version or not agent.npc.Parent then
			return
		end
		agent.navigation_pending = false
		local current_destination = agent.navigation_destination
		if not current_destination or (current_destination - destination).Magnitude > DESTINATION_CHANGE_DISTANCE then
			agent.navigation_repath_at = 0
			return
		end
		local waypoints = computed and path.Status == Enum.PathStatus.Success and path:GetWaypoints() or nil
		if not waypoints or #waypoints == 0 then
			agent.navigation_repath_at = os.clock() + FAILED_ROUTE_RETRY_INTERVAL
			return
		end
		apply_route(agent, path, waypoints, destination, now, combat_movement)
	end)
end

local function update_stuck_state(agent, destination, now)
	if now < (agent.navigation_stuck_check_at or 0) then
		return
	end
	local previous_position = agent.navigation_last_position or agent.root.Position
	local movement = (agent.root.Position - previous_position).Magnitude
	local destination_distance = (destination - agent.root.Position).Magnitude
	agent.navigation_last_position = agent.root.Position
	agent.navigation_stuck_check_at = now + STUCK_CHECK_INTERVAL
	if destination_distance > STUCK_DESTINATION_DISTANCE and movement < STUCK_MOVEMENT_DISTANCE then
		agent.navigation_stuck_count = (agent.navigation_stuck_count or 0) + 1
	else
		agent.navigation_stuck_count = 0
	end
	if agent.navigation_stuck_count >= 2 then
		agent.navigation_stuck_count = 0
		agent.navigation_repath_at = 0
		clear_route(agent)
	end
end

local function follow_route(agent, destination)
	local waypoints = agent.navigation_waypoints
	local waypoint_index = agent.navigation_waypoint_index
	if not waypoints or not waypoint_index then
		agent.humanoid:MoveTo(destination)
		return
	end
	while waypoint_index < #waypoints
		and (waypoints[waypoint_index].Position - agent.root.Position).Magnitude <= WAYPOINT_REACH_DISTANCE
	do
		waypoint_index += 1
	end
	agent.navigation_waypoint_index = waypoint_index
	local waypoint = waypoints[waypoint_index]
	if not waypoint then
		agent.humanoid:MoveTo(destination)
		return
	end
	agent.humanoid:MoveTo(waypoint.Position)
end

function npc_navigation_controller.move_to(agent, destination: Vector3, now: number, combat_movement: boolean?)
	if typeof(destination) ~= "Vector3" then
		return
	end
	local previous_destination = agent.navigation_destination
	agent.navigation_destination = destination
	if not previous_destination or (previous_destination - destination).Magnitude > DESTINATION_CHANGE_DISTANCE then
		agent.navigation_repath_at = 0
	end
	update_stuck_state(agent, destination, now)
	if now >= (agent.navigation_repath_at or 0) then
		request_route(agent, destination, now, combat_movement == true)
		agent.navigation_repath_at = now + FAILED_ROUTE_RETRY_INTERVAL
	end
	follow_route(agent, destination)
end

function npc_navigation_controller.stop(agent)
	agent.navigation_version = (agent.navigation_version or 0) + 1
	agent.navigation_pending = false
	agent.navigation_destination = nil
	agent.navigation_route_destination = nil
	agent.navigation_repath_at = 0
	agent.navigation_stuck_count = 0
	clear_route(agent)
	agent.humanoid:MoveTo(agent.root.Position)
end

function npc_navigation_controller.cleanup(agent)
	npc_navigation_controller.stop(agent)
end

return npc_navigation_controller
