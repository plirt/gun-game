local RunService = game:GetService("RunService")

local ServerConstants = require(script.Parent.ServerConstants)

local LagCompensationService = {}

type PartSample = {
	part: BasePart,
	cframe: CFrame,
	size: Vector3,
}

type CharacterSample = {
	entity: Instance,
	character: Model,
	humanoid: Humanoid,
	root_cframe: CFrame,
	parts: { PartSample },
	part_lookup: { [BasePart]: PartSample },
	part_count: number,
	bounds_radius: number,
}

type HistorySlot = {
	time: number,
	characters: { CharacterSample },
	character_lookup: { [Model]: CharacterSample },
	character_count: number,
	spatial_cells: { [string]: { CharacterSample } },
	spatial_buckets: { { CharacterSample } },
	spatial_bucket_count: number,
}

type TrackedCharacter = {
	humanoid: Humanoid,
	character: Model,
	root: BasePart?,
	parts: { BasePart },
	part_count: number,
	dirty: boolean,
	child_added: RBXScriptConnection,
	child_removed: RBXScriptConnection,
	ancestry_changed: RBXScriptConnection,
}

export type Snapshot = {
	time: number,
	before: HistorySlot,
	after: HistorySlot,
	alpha: number,
	projectile_elapsed: number?,
	view_delay: number?,
}

local HISTORY_CAPACITY = math.max(
	4,
	math.ceil(ServerConstants.LAG_COMPENSATION_HISTORY_SECONDS / ServerConstants.LAG_COMPENSATION_SAMPLE_INTERVAL) + 3
)
local history: { HistorySlot } = table.create(HISTORY_CAPACITY)
local history_count = 0
local history_write_index = 0
local tracked_humanoids: { [Humanoid]: TrackedCharacter } = {}
local sampled_characters: { [Model]: boolean } = {}
local candidate_characters: { Model } = {}
local candidate_lookup: { [Model]: boolean } = {}
local spatial_cell_size = ServerConstants.LAG_COMPENSATION_SPATIAL_CELL_SIZE
local accumulator = 0

local function refresh_tracked_parts(tracked: TrackedCharacter)
	if not tracked.dirty then
		return
	end

	local part_count = 0
	local fallback_root = nil
	for _, child in tracked.character:GetChildren() do
		if child:IsA("BasePart") then
			fallback_root = fallback_root or child
			if child.Transparency < 1 and child.CanQuery then
				part_count += 1
				tracked.parts[part_count] = child
			end
		end
	end
	for index = part_count + 1, tracked.part_count do
		tracked.parts[index] = nil
	end
	local humanoid_root = tracked.character:FindFirstChild("HumanoidRootPart")
	tracked.root = humanoid_root and humanoid_root:IsA("BasePart") and humanoid_root or tracked.character.PrimaryPart or fallback_root
	tracked.part_count = part_count
	tracked.dirty = false
end

local function untrack_humanoid(humanoid: Humanoid)
	local tracked = tracked_humanoids[humanoid]
	if not tracked then
		return
	end
	tracked_humanoids[humanoid] = nil
	tracked.child_added:Disconnect()
	tracked.child_removed:Disconnect()
	tracked.ancestry_changed:Disconnect()
end

local function track_humanoid(humanoid: Humanoid): TrackedCharacter?
	local existing = tracked_humanoids[humanoid]
	if existing then
		return existing
	end
	local character = humanoid.Parent
	if not character or not character:IsA("Model") then
		return nil
	end

	local tracked = {
		humanoid = humanoid,
		character = character,
		root = nil,
		parts = {},
		part_count = 0,
		dirty = true,
		child_added = nil,
		child_removed = nil,
		ancestry_changed = nil,
	}
	tracked_humanoids[humanoid] = tracked
	tracked.child_added = character.ChildAdded:Connect(function(child)
		if child:IsA("BasePart") then
			tracked.dirty = true
		end
	end)
	tracked.child_removed = character.ChildRemoved:Connect(function(child)
		if child:IsA("BasePart") then
			tracked.dirty = true
		end
	end)
	tracked.ancestry_changed = humanoid.AncestryChanged:Connect(function(_, parent)
		if not parent then
			untrack_humanoid(humanoid)
		end
	end)
	return tracked
end

local function get_cell_coordinate(value: number): number
	return math.floor(value / spatial_cell_size)
end

local function get_cell_key(x: number, y: number, z: number): string
	return tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)
end

local function reset_spatial_cells(slot: HistorySlot)
	for index = 1, slot.spatial_bucket_count do
		table.clear(slot.spatial_buckets[index])
	end
	table.clear(slot.spatial_cells)
	slot.spatial_bucket_count = 0
end

local function get_spatial_bucket(slot: HistorySlot, x: number, y: number, z: number): { CharacterSample }
	local key = get_cell_key(x, y, z)
	local bucket = slot.spatial_cells[key]
	if bucket then
		return bucket
	end
	local next_index = slot.spatial_bucket_count + 1
	bucket = slot.spatial_buckets[next_index]
	if not bucket then
		bucket = {}
		slot.spatial_buckets[next_index] = bucket
	end
	slot.spatial_bucket_count = next_index
	slot.spatial_cells[key] = bucket
	return bucket
end

local function add_spatial_sample(slot: HistorySlot, sample: CharacterSample)
	local center = sample.root_cframe.Position
	local radius = sample.bounds_radius
	local minimum = center - Vector3.new(radius, radius, radius)
	local maximum = center + Vector3.new(radius, radius, radius)
	for x = get_cell_coordinate(minimum.X), get_cell_coordinate(maximum.X) do
		for y = get_cell_coordinate(minimum.Y), get_cell_coordinate(maximum.Y) do
			for z = get_cell_coordinate(minimum.Z), get_cell_coordinate(maximum.Z) do
				local bucket = get_spatial_bucket(slot, x, y, z)
				bucket[#bucket + 1] = sample
			end
		end
	end
end

local function get_or_create_slot(slot_index: number): HistorySlot
	local slot = history[slot_index]
	if slot then
		return slot
	end
	slot = {
		time = 0,
		characters = {},
		character_lookup = {},
		character_count = 0,
		spatial_cells = {},
		spatial_buckets = {},
		spatial_bucket_count = 0,
	}
	history[slot_index] = slot
	return slot
end

local function write_character_sample(slot: HistorySlot, entity: Instance, tracked: TrackedCharacter)
	if tracked.humanoid.Health <= 0 or not tracked.character.Parent then
		return
	end
	refresh_tracked_parts(tracked)
	local root = tracked.root
	if not root or not root.Parent or tracked.part_count <= 0 then
		return
	end

	local next_index = slot.character_count + 1
	local character_sample = slot.characters[next_index]
	if not character_sample then
		character_sample = {
			entity = entity,
			character = tracked.character,
			humanoid = tracked.humanoid,
			root_cframe = root.CFrame,
			parts = {},
			part_lookup = {},
			part_count = 0,
			bounds_radius = 0,
		}
		slot.characters[next_index] = character_sample
	end

	character_sample.entity = entity
	character_sample.character = tracked.character
	character_sample.humanoid = tracked.humanoid
	character_sample.root_cframe = root.CFrame
	character_sample.part_count = 0
	character_sample.bounds_radius = 0
	table.clear(character_sample.part_lookup)
	for index = 1, tracked.part_count do
		local part = tracked.parts[index]
		if part.Parent ~= tracked.character or part.Transparency >= 1 or not part.CanQuery then
			continue
		end
		local part_index = character_sample.part_count + 1
		local part_sample = character_sample.parts[part_index]
		if not part_sample then
			part_sample = {
				part = part,
				cframe = part.CFrame,
				size = part.Size,
			}
			character_sample.parts[part_index] = part_sample
		end
		part_sample.part = part
		part_sample.cframe = part.CFrame
		part_sample.size = part.Size
		character_sample.part_count = part_index
		character_sample.part_lookup[part] = part_sample
		character_sample.bounds_radius = math.max(
			character_sample.bounds_radius,
			(part.Position - root.Position).Magnitude + part.Size.Magnitude * 0.5
		)
	end
	if character_sample.part_count <= 0 then
		return
	end
	slot.character_count = next_index
	slot.character_lookup[tracked.character] = character_sample
	add_spatial_sample(slot, character_sample)
end

local function add_character_sample(slot: HistorySlot, entity: Instance, character: Model)
	local humanoid = character:FindFirstChildWhichIsA("Humanoid")
	if not humanoid then
		return
	end
	local tracked = track_humanoid(humanoid)
	if tracked then
		write_character_sample(slot, entity, tracked)
	end
end

local function take_sample(players: Players)
	history_write_index = history_write_index % HISTORY_CAPACITY + 1
	history_count = math.min(history_count + 1, HISTORY_CAPACITY)

	local slot = get_or_create_slot(history_write_index)
	slot.time = workspace:GetServerTimeNow()
	slot.character_count = 0
	table.clear(slot.character_lookup)
	reset_spatial_cells(slot)
	table.clear(sampled_characters)

	for _, player in players:GetPlayers() do
		local character = player.Character
		if not character then
			continue
		end
		sampled_characters[character] = true
		add_character_sample(slot, player, character)
	end

	for humanoid, tracked in tracked_humanoids do
		local character = tracked.character
		if humanoid.Health <= 0 or not character.Parent or sampled_characters[character] then
			continue
		end
		sampled_characters[character] = true
		write_character_sample(slot, character, tracked)
	end
end

local function clamp_target_time(target_time)
	local now = workspace:GetServerTimeNow()
	if type(target_time) ~= "number" then
		return now
	end
	if target_time > now + ServerConstants.LAG_COMPENSATION_FUTURE_GRACE then
		return now
	end
	return math.clamp(target_time, now - ServerConstants.LAG_COMPENSATION_HISTORY_SECONDS, now)
end

local function get_history_slot(logical_index: number): HistorySlot
	local oldest_index = (history_write_index - history_count) % HISTORY_CAPACITY + 1
	local physical_index = (oldest_index + logical_index - 2) % HISTORY_CAPACITY + 1
	return history[physical_index]
end

local function find_samples_at(target_time): (HistorySlot?, HistorySlot?)
	if history_count <= 0 then
		return nil, nil
	end

	local oldest = get_history_slot(1)
	local newest = get_history_slot(history_count)
	if target_time <= oldest.time then
		return oldest, oldest
	end
	if target_time >= newest.time then
		return newest, newest
	end

	local low = 1
	local high = history_count
	while low <= high do
		local middle = math.floor((low + high) * 0.5)
		if get_history_slot(middle).time <= target_time then
			low = middle + 1
		else
			high = middle - 1
		end
	end
	return get_history_slot(math.max(low - 1, 1)), get_history_slot(math.min(low, history_count))
end

local function get_axis_distance(origin_axis, direction_axis, half_axis, min_time, max_time)
	if math.abs(direction_axis) < 1e-6 then
		if origin_axis < -half_axis or origin_axis > half_axis then
			return nil
		end
		return min_time, max_time
	end
	local near_time = (-half_axis - origin_axis) / direction_axis
	local far_time = (half_axis - origin_axis) / direction_axis
	if near_time > far_time then
		near_time, far_time = far_time, near_time
	end
	min_time = math.max(min_time, near_time)
	max_time = math.min(max_time, far_time)
	if min_time > max_time then
		return nil
	end
	return min_time, max_time
end

local function ray_box_distance(origin: Vector3, direction: Vector3, cframe: CFrame, size: Vector3, padding: number): number?
	local local_origin = cframe:PointToObjectSpace(origin)
	local local_direction = cframe:VectorToObjectSpace(direction)
	local min_time = -math.huge
	local max_time = math.huge
	local half_size = size * 0.5 + Vector3.new(padding, padding, padding)

	local next_min_time, next_max_time = get_axis_distance(
		local_origin.X,
		local_direction.X,
		half_size.X,
		min_time,
		max_time
	)
	if not next_min_time then
		return nil
	end
	min_time = next_min_time
	max_time = next_max_time

	next_min_time, next_max_time = get_axis_distance(
		local_origin.Y,
		local_direction.Y,
		half_size.Y,
		min_time,
		max_time
	)
	if not next_min_time then
		return nil
	end
	min_time = next_min_time
	max_time = next_max_time

	next_min_time, next_max_time = get_axis_distance(
		local_origin.Z,
		local_direction.Z,
		half_size.Z,
		min_time,
		max_time
	)
	if not next_min_time then
		return nil
	end
	min_time = next_min_time
	max_time = next_max_time

	if max_time < 0 then
		return nil
	end
	return math.max(min_time, 0)
end

local function test_part(
	before_part: PartSample?,
	after_part: PartSample?,
	alpha: number,
	segment_origin: Vector3,
	direction: Vector3,
	length: number,
	padding: number,
	best_distance: number,
	best_part: BasePart?
): (number, BasePart?)
	local part_sample = before_part or after_part
	if not part_sample or not part_sample.part.Parent then
		return best_distance, best_part
	end
	local rewound_cframe = part_sample.cframe
	local rewound_size = part_sample.size
	if before_part and after_part then
		rewound_cframe = before_part.cframe:Lerp(after_part.cframe, alpha)
		rewound_size = before_part.size:Lerp(after_part.size, alpha)
	end
	local distance = ray_box_distance(segment_origin, direction, rewound_cframe, rewound_size, padding)
	if distance and distance <= length and distance < best_distance then
		return distance, part_sample.part
	end
	return best_distance, best_part
end

local function test_character(
	before_character: CharacterSample?,
	after_character: CharacterSample?,
	alpha: number,
	shooter: Instance,
	segment_origin: Vector3,
	direction: Vector3,
	length: number,
	padding: number,
	best_distance: number,
	best_part: BasePart?
): (number, BasePart?)
	local character_sample = before_character or after_character
	if not character_sample or character_sample.entity == shooter or not character_sample.character.Parent then
		return best_distance, best_part
	end
	local rewound_root_cframe = character_sample.root_cframe
	local bounds_radius = character_sample.bounds_radius
	if before_character and after_character then
		rewound_root_cframe = before_character.root_cframe:Lerp(after_character.root_cframe, alpha)
		bounds_radius = math.max(before_character.bounds_radius, after_character.bounds_radius)
	end
	local center_offset = rewound_root_cframe.Position - segment_origin
	local center_distance = math.clamp(center_offset:Dot(direction), 0, length)
	local closest_position = segment_origin + direction * center_distance
	if (closest_position - rewound_root_cframe.Position).Magnitude > bounds_radius + padding then
		return best_distance, best_part
	end

	if before_character then
		for index = 1, before_character.part_count do
			local before_part = before_character.parts[index]
			local after_part = after_character and after_character.part_lookup[before_part.part] or nil
			best_distance, best_part = test_part(
				before_part,
				after_part,
				alpha,
				segment_origin,
				direction,
				length,
				padding,
				best_distance,
				best_part
			)
		end
	end
	if after_character then
		for index = 1, after_character.part_count do
			local after_part = after_character.parts[index]
			if before_character and before_character.part_lookup[after_part.part] then
				continue
			end
			best_distance, best_part = test_part(
				nil,
				after_part,
				alpha,
				segment_origin,
				direction,
				length,
				padding,
				best_distance,
				best_part
			)
		end
	end
	return best_distance, best_part
end

local function add_cell_candidates(slot: HistorySlot, x: number, y: number, z: number)
	local bucket = slot.spatial_cells[get_cell_key(x, y, z)]
	if not bucket then
		return
	end
	for _, sample in bucket do
		local character = sample.character
		if not candidate_lookup[character] then
			candidate_lookup[character] = true
			candidate_characters[#candidate_characters + 1] = character
		end
	end
end

local function get_axis_traversal(origin_axis: number, segment_axis: number, cell_axis: number): (number, number, number)
	if segment_axis > 0 then
		return 1, ((cell_axis + 1) * spatial_cell_size - origin_axis) / segment_axis, spatial_cell_size / segment_axis
	elseif segment_axis < 0 then
		return -1, (cell_axis * spatial_cell_size - origin_axis) / segment_axis, -spatial_cell_size / segment_axis
	end
	return 0, math.huge, math.huge
end

local function collect_segment_candidates(slot: HistorySlot, segment_origin: Vector3, segment: Vector3)
	local x = get_cell_coordinate(segment_origin.X)
	local y = get_cell_coordinate(segment_origin.Y)
	local z = get_cell_coordinate(segment_origin.Z)
	local segment_end = segment_origin + segment
	local end_x = get_cell_coordinate(segment_end.X)
	local end_y = get_cell_coordinate(segment_end.Y)
	local end_z = get_cell_coordinate(segment_end.Z)
	local step_x, max_x, delta_x = get_axis_traversal(segment_origin.X, segment.X, x)
	local step_y, max_y, delta_y = get_axis_traversal(segment_origin.Y, segment.Y, y)
	local step_z, max_z, delta_z = get_axis_traversal(segment_origin.Z, segment.Z, z)
	add_cell_candidates(slot, x, y, z)
	for _ = 1, 512 do
		if x == end_x and y == end_y and z == end_z then
			break
		end
		local next_crossing = math.min(max_x, max_y, max_z)
		if next_crossing > 1 then
			break
		end
		if max_x <= next_crossing + 1e-9 then
			x += step_x
			max_x += delta_x
		end
		if max_y <= next_crossing + 1e-9 then
			y += step_y
			max_y += delta_y
		end
		if max_z <= next_crossing + 1e-9 then
			z += step_z
			max_z += delta_z
		end
		add_cell_candidates(slot, x, y, z)
	end
end

local function find_segment_hit(
	snapshot: Snapshot,
	shooter: Instance,
	segment_origin: Vector3,
	segment: Vector3,
	hitbox_padding: number?
)
	local length = segment.Magnitude
	if length <= 0 then
		return nil
	end

	local before = snapshot.before
	local after = snapshot.after
	local direction = segment.Unit
	local padding = math.max(hitbox_padding or ServerConstants.LAG_COMPENSATION_HITBOX_PADDING, 0)
	local best_distance = math.huge
	local best_part = nil

	table.clear(candidate_characters)
	table.clear(candidate_lookup)
	collect_segment_candidates(before, segment_origin, segment)
	if after ~= before then
		collect_segment_candidates(after, segment_origin, segment)
	end
	for _, character in candidate_characters do
		best_distance, best_part = test_character(
			before.character_lookup[character],
			after.character_lookup[character],
			snapshot.alpha,
			shooter,
			segment_origin,
			direction,
			length,
			padding,
			best_distance,
			best_part
		)
	end

	if not best_part then
		return nil
	end
	return {
		distance = best_distance,
		part = best_part,
		position = segment_origin + direction * best_distance,
	}
end

function LagCompensationService.GetSnapshot(fire_time): Snapshot?
	local target_time = clamp_target_time(fire_time)
	local before, after = find_samples_at(target_time)
	if not before or not after then
		return nil
	end
	local alpha = 0
	if after.time > before.time then
		alpha = math.clamp((target_time - before.time) / (after.time - before.time), 0, 1)
	end
	return {
		time = target_time,
		before = before,
		after = after,
		alpha = alpha,
	}
end

function LagCompensationService.GetShooterViewDelay(player): number
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return 0
	end
	local ping = 0
	local ok, result = pcall(function()
		return player:GetNetworkPing()
	end)
	if ok and type(result) == "number" then
		ping = result
	end
	-- Network ping is round-trip time; only the server-to-client half contributes
	-- to the age of the target pose the shooter rendered.
	local view_delay = ping * 0.5 + ServerConstants.LAG_COMPENSATION_VIEW_INTERPOLATION_SECONDS
	return math.clamp(view_delay, 0, ServerConstants.LAG_COMPENSATION_MAX_VIEW_DELAY_SECONDS)
end

function LagCompensationService.GetProjectileSnapshot(fire_time, projectile_elapsed, view_delay)
	if type(fire_time) ~= "number" then
		return LagCompensationService.GetSnapshot(nil)
	end
	local target_time = fire_time + math.max(projectile_elapsed or 0, 0) - math.max(view_delay or 0, 0)
	local now = workspace:GetServerTimeNow()
	if target_time > now + ServerConstants.LAG_COMPENSATION_FUTURE_GRACE then
		return nil
	end
	if target_time < now - ServerConstants.LAG_COMPENSATION_HISTORY_SECONDS then
		return nil
	end
	local snapshot = LagCompensationService.GetSnapshot(target_time)
	if snapshot then
		snapshot.projectile_elapsed = math.max(projectile_elapsed or 0, 0)
		snapshot.view_delay = math.max(view_delay or 0, 0)
	end
	return snapshot
end

function LagCompensationService.FindSegmentHit(snapshot, shooter, segment_origin, segment, hitbox_padding)
	if not snapshot then
		return nil
	end
	return find_segment_hit(snapshot, shooter, segment_origin, segment, hitbox_padding)
end

local function track_existing_humanoids()
	for _, descendant in workspace:GetDescendants() do
		if descendant:IsA("Humanoid") then
			track_humanoid(descendant)
		end
	end
end

function LagCompensationService.Setup(players: Players)
	track_existing_humanoids()
	workspace.DescendantAdded:Connect(function(descendant)
		if descendant:IsA("Humanoid") then
			track_humanoid(descendant)
		end
	end)
	RunService.Heartbeat:Connect(function(delta_time)
		accumulator += delta_time
		if accumulator < ServerConstants.LAG_COMPENSATION_SAMPLE_INTERVAL then
			return
		end
		accumulator %= ServerConstants.LAG_COMPENSATION_SAMPLE_INTERVAL
		take_sample(players)
	end)
	take_sample(players)
end

return LagCompensationService
