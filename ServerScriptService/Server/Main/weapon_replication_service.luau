local weapon_replication_service = {}

local MAX_REPLICATION_DISTANCE = 250
local MAX_VISUAL_DIRECTIONS = 4
local MAX_SHOTS_PER_BATCH = 48

export type Dependencies = {
	Players: Players,
	weapon_replicate_remote: UnreliableRemoteEvent,
}

local pending_states = setmetatable({}, { __mode = "k" })

local function get_player_root(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return root and root:IsA("BasePart") and root or nil
end

local function get_visual_directions(directions: { Vector3 }, limit: number): { Vector3 }
	local visual_directions = {}
	for index = 1, math.min(#directions, limit) do
		table.insert(visual_directions, directions[index])
	end
	return visual_directions
end

local function flush(dependencies, state)
	state.scheduled = false
	local remote = dependencies.weapon_replicate_remote
	for player, shots in state.by_player do
		state.by_player[player] = nil
		if player.Parent then
			for start_index = 1, #shots, MAX_SHOTS_PER_BATCH do
				local batch = {}
				local end_index = math.min(start_index + MAX_SHOTS_PER_BATCH - 1, #shots)
				for shot_index = start_index, end_index do
					table.insert(batch, shots[shot_index])
				end
				remote:FireClient(player, batch)
			end
		end
	end
end

local function get_state(dependencies)
	local state = pending_states[dependencies]
	if state then
		return state
	end
	state = {
		by_player = setmetatable({}, { __mode = "k" }),
		scheduled = false,
	}
	pending_states[dependencies] = state
	return state
end

function weapon_replication_service.queue_fire(
	dependencies: Dependencies,
	shooter: Instance,
	gun_name: string,
	origin: Vector3,
	directions: { Vector3 },
	play_sound: boolean?
)
	if #directions == 0 then
		return
	end
	local state = get_state(dependencies)
	local direction_limit = shooter:IsA("Player") and MAX_VISUAL_DIRECTIONS or 1
	local visual_directions = get_visual_directions(directions, direction_limit)
	for _, player in dependencies.Players:GetPlayers() do
		if player ~= shooter then
			local root = get_player_root(player)
			if root and (root.Position - origin).Magnitude <= MAX_REPLICATION_DISTANCE then
				local shots = state.by_player[player]
				if not shots then
					shots = {}
					state.by_player[player] = shots
				end
				table.insert(shots, { shooter, gun_name, origin, visual_directions, play_sound ~= false })
			end
		end
	end
	if not state.scheduled then
		state.scheduled = true
		task.defer(flush, dependencies, state)
	end
end

function weapon_replication_service.replicate_fire(
	dependencies: Dependencies,
	player: Player,
	gun_name: string,
	origin: Vector3,
	directions: { Vector3 }
)
	weapon_replication_service.queue_fire(dependencies, player, gun_name, origin, directions, true)
end

return weapon_replication_service
