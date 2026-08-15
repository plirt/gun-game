local NpcSpawnController = {}

local NpcMapProfiles = require(script.Parent.NpcMapProfiles)
local NpcRegistry = require(script.Parent.NpcRegistry)
local NpcValues = require(script.Parent.NpcValues)

local DEFAULT_MAP_ID = "Default"
local spawn_random = Random.new()

local function resolve_map_profile(map_id)
	local profile = NpcMapProfiles[map_id]

	if profile then
		return map_id, profile
	end

	return DEFAULT_MAP_ID, NpcMapProfiles[DEFAULT_MAP_ID]
end

local function refresh_humanoid(npc)
	local humanoid = npc:FindFirstChildWhichIsA("Humanoid")

	if not humanoid then
		return nil
	end

	humanoid.BreakJointsOnDeath = false
	humanoid.RequiresNeck = false
	humanoid.Health = humanoid.MaxHealth
	humanoid.Jump = false
	humanoid.JumpPower = 0
	humanoid.JumpHeight = 0
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
	humanoid:ChangeState(Enum.HumanoidStateType.Running)

	return humanoid
end

local function get_spawn_cframe_from_instance(spawn_instance)
	if spawn_instance:IsA("BasePart") then
		return spawn_instance.CFrame
	end

	if spawn_instance:IsA("Attachment") then
		return spawn_instance.WorldCFrame
	end

	if spawn_instance:IsA("Model") then
		return spawn_instance:GetPivot()
	end

	return nil
end

local function get_pseudo_spawn_locations()
	local folder = workspace:FindFirstChild("PseudoSpawnLocations")
	local locations = {}

	if not folder then
		warn("PseudoSpawnLocations folder missing")
		return locations
	end

	for _, spawn_instance in folder:GetDescendants() do
		local spawn_cframe = get_spawn_cframe_from_instance(spawn_instance)

		if spawn_cframe then
			table.insert(locations, spawn_cframe)
		end
	end

	if #locations == 0 then
		warn("PseudoSpawnLocations has no valid spawn parts")
	end

	return locations
end

local function pick_spawn_cframe(spawn_locations, used_spawn_indexes, fallback_cframe)
	if #spawn_locations == 0 then
		return fallback_cframe
	end

	local available_indexes = {}

	for index in spawn_locations do
		if not used_spawn_indexes[index] then
			table.insert(available_indexes, index)
		end
	end

	if #available_indexes == 0 then
		table.clear(used_spawn_indexes)

		for index in spawn_locations do
			table.insert(available_indexes, index)
		end
	end

	local picked_index = available_indexes[spawn_random:NextInteger(1, #available_indexes)]
	local spawn_cframe = spawn_locations[picked_index]
	local offset = Vector3.new(spawn_random:NextNumber(-2.5, 2.5), 0, spawn_random:NextNumber(-2.5, 2.5))

	used_spawn_indexes[picked_index] = true

	return spawn_cframe + offset
end

local function get_template_npc(replicated_storage: ReplicatedStorage)
	local templates = replicated_storage:FindFirstChild("Templates")
	local dummy = templates and templates:FindFirstChild("Dummy")

	if dummy and dummy:IsA("Model") and dummy:FindFirstChildWhichIsA("Humanoid") then
		return dummy
	end

	warn("ReplicatedStorage.Templates.Dummy missing or invalid")

	return nil
end

local function clone_template(template, map_id, definition, spawn_cframe)
	local npc = template:Clone()

	npc.Name = "AI_" .. map_id .. "_" .. definition.id

	NpcValues.WriteBool(npc, "managed_npc", true)
	NpcValues.WriteString(npc, "npc_id", definition.id)
	NpcValues.WriteString(npc, "npc_type", definition.npc_type or "Default")
	NpcValues.WriteString(npc, "map_id", map_id)

	if definition.gun_id then
		NpcValues.WriteString(npc, "gun_id", definition.gun_id)
	end

	if definition.fake_fright_min_time then
		NpcValues.WriteNumber(npc, "fake_fright_min_time", definition.fake_fright_min_time)
	end

	if definition.fake_fright_max_time then
		NpcValues.WriteNumber(npc, "fake_fright_max_time", definition.fake_fright_max_time)
	end

	npc:PivotTo(spawn_cframe)
	refresh_humanoid(npc)

	return npc
end

function NpcSpawnController.Clear(map_id: string?)
	NpcRegistry.Clear(map_id)
end

function NpcSpawnController.Ensure(replicated_storage: ReplicatedStorage, requested_map_id: string, max_agents: number, max_spawn_count: number?)
	local map_id, profile = resolve_map_profile(requested_map_id)

	if not profile then
		warn("No NPC map profile found")
		return map_id
	end

	local template = get_template_npc(replicated_storage)

	if not template then
		return map_id
	end

	local spawn_locations = get_pseudo_spawn_locations()
	local used_spawn_indexes = {}
	local fallback_origin = profile.spawn_origin or Vector3.zero
	local existing_ids = {}
	local existing_count = 0
	for _, npc in NpcRegistry.GetByMap(map_id) do
		local humanoid = npc:FindFirstChildWhichIsA("Humanoid")
		if humanoid and humanoid.Health > 0 then
			existing_count += 1
			existing_ids[NpcValues.ReadString(npc, "npc_id", npc.Name)] = true
		end
	end
	local target_count = max_agents or #profile.agents
	local spawn_count = math.max(target_count - existing_count, 0)
	if type(max_spawn_count) == "number" then
		spawn_count = math.min(spawn_count, math.max(math.floor(max_spawn_count), 0))
	end
	local spawned = 0
	for _, definition in profile.agents do
		if spawned >= spawn_count then
			break
		end
		if existing_ids[definition.id] then
			continue
		end
		local fallback_cframe = CFrame.new(fallback_origin + (definition.offset or Vector3.zero))
		local spawn_cframe = pick_spawn_cframe(spawn_locations, used_spawn_indexes, fallback_cframe)
		local npc = clone_template(template, map_id, definition, spawn_cframe)
		NpcRegistry.Register(npc)
		refresh_humanoid(npc)
		existing_ids[definition.id] = true
		spawned += 1
	end

	return map_id
end

function NpcSpawnController.Trim(max_agents: number)
	local generated = {}
	for _, npc in NpcRegistry.GetAll() do
		local humanoid = npc:FindFirstChildWhichIsA("Humanoid")
		if humanoid and humanoid.Health > 0 then
			table.insert(generated, npc)
		end
	end
	table.sort(generated, function(a, b)
		return a.Name < b.Name
	end)
	for index = max_agents + 1, #generated do
		NpcRegistry.Remove(generated[index])
	end
end

function NpcSpawnController.IsGenerated(npc: Model): boolean
	return NpcRegistry.IsManaged(npc)
end

return NpcSpawnController
