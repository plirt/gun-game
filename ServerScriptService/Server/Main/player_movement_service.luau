local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MovementConfig = require(ReplicatedStorage.Modules.Shared.MovementConfig)
local MovementSimulation = require(ReplicatedStorage.Modules.Shared.MovementSimulation)

local player_movement_service = {}

local movement_states = setmetatable({}, { __mode = "k" })

local function get_or_create_remote(ctx, name: string, class_name: "RemoteEvent" | "UnreliableRemoteEvent")
	local remote = ctx.remotes:FindFirstChild(name)
	if remote and remote.ClassName == class_name then
		return remote
	end
	if remote then
		remote:Destroy()
	end
	remote = Instance.new(class_name)
	remote.Name = name
	remote.Parent = ctx.remotes
	return remote
end

local function new_state(generation: string, base_hip_height: number?, base_ground_clearance: number?, authoritative_cframe: CFrame?)
	return {
		generation = generation,
		last_sequence = 0,
		simulated_time = 0,
		started_at = os.clock(),
		last_snapshot_at = 0,
		base_hip_height = base_hip_height,
		base_ground_clearance = base_ground_clearance,
		authoritative_cframe = authoritative_cframe,
		horizontal_velocity = Vector3.zero,
		vertical_velocity = 0,
		grounded = false,
		crouch_pose_alpha = 0,
		crouch_motor_bases = {},
		crouching = false,
		sprinting = false,
		aiming = false,
	}
end

local function get_state(player: Player)
	local state = movement_states[player]
	if state then
		return state
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local base_hip_height = humanoid and math.max(0, humanoid.HipHeight) or nil
	local base_ground_clearance = character and root and root:IsA("BasePart")
		and MovementSimulation.get_ground_clearance(character, root)
		or nil
	state = new_state(HttpService:GenerateGUID(false), base_hip_height, base_ground_clearance, root and root:IsA("BasePart") and root.CFrame or nil)
	movement_states[player] = state
	return state
end

local function get_character_parts(player: Player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not character
		or not humanoid
		or humanoid.Health <= 0
		or not root
		or not root:IsA("BasePart")
	then
		return nil
	end
	return character, humanoid, root
end

local function make_raycast_params(character: Model): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	params.IgnoreWater = true
	return params
end

local function lock_native_movement(humanoid: Humanoid)
	humanoid.WalkSpeed = 0
	humanoid.Jump = false
	humanoid.JumpPower = 0
	humanoid.JumpHeight = 0
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
end

local function apply_crouch_height(state, character: Model, humanoid: Humanoid)
	if state.base_hip_height == nil then
		state.base_hip_height = math.max(0, humanoid.HipHeight)
	end
	humanoid.HipHeight = state.crouching
		and state.base_hip_height + MovementConfig.CROUCH_HIP_HEIGHT_OFFSET
		or state.base_hip_height
	character:SetAttribute("Crouching", state.crouching)
end

local function get_crouch_motor_offset(motor: Motor6D): CFrame
	if motor.Name == "RootJoint" or motor.Name == "Root" then
		return CFrame.new(0, 0, 0.14) * CFrame.Angles(math.rad(10), 0, 0)
	end
	if motor.Name == "Right Hip" or motor.Name == "RightHip" then
		return CFrame.Angles(math.rad(-30), 0, math.rad(6))
	end
	if motor.Name == "Left Hip" or motor.Name == "LeftHip" then
		return CFrame.Angles(math.rad(-30), 0, math.rad(-6))
	end
	if motor.Name == "CharacterGunMotor" then
		return CFrame.new(0, 0, 0.12) * CFrame.Angles(math.rad(10), 0, 0)
	end
	return CFrame.identity
end

local function apply_crouch_pose(state, character: Model, delta_time: number)
	local root = character:FindFirstChild("HumanoidRootPart")
	local torso = character:FindFirstChild("Torso") or character:FindFirstChild("LowerTorso")
	local motors = {
		root and (root:FindFirstChild("RootJoint") or root:FindFirstChild("Root")),
		root and root:FindFirstChild("CharacterGunMotor"),
		torso and (torso:FindFirstChild("Right Hip") or torso:FindFirstChild("RightHip")),
		torso and (torso:FindFirstChild("Left Hip") or torso:FindFirstChild("LeftHip")),
	}
	local target = state.crouching and 1 or 0
	state.crouch_pose_alpha += (target - state.crouch_pose_alpha) * math.clamp(delta_time * 12, 0, 1)
	local pose_alpha = state.crouch_pose_alpha * state.crouch_pose_alpha * (3 - 2 * state.crouch_pose_alpha)
	for _, motor in motors do
		if motor and motor:IsA("Motor6D") then
			local base_c0 = state.crouch_motor_bases[motor]
			if not base_c0 then
				base_c0 = motor.C0
				state.crouch_motor_bases[motor] = base_c0
			end
			motor.C0 = base_c0:Lerp(base_c0 * get_crouch_motor_offset(motor), pose_alpha)
		end
	end
	for motor in state.crouch_motor_bases do
		if not motor.Parent then
			state.crouch_motor_bases[motor] = nil
		end
	end
end

local function claim_network_ownership(root: BasePart, player: Player)
	pcall(function()
		root:SetNetworkOwner(player)
	end)
end

local function configure_character(ctx, player: Player, character: Model)
	local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 5)
	local root = character:FindFirstChild("HumanoidRootPart") or character:WaitForChild("HumanoidRootPart", 5)
	if not humanoid or not root or not root:IsA("BasePart") then
		return
	end
	lock_native_movement(humanoid)
	claim_network_ownership(root, player)
	task.delay(0.25, function()
		if root.Parent then
			claim_network_ownership(root, player)
		end
	end)
	humanoid:GetPropertyChangedSignal("Jump"):Connect(function()
		if humanoid.Jump then
			humanoid.Jump = false
		end
	end)
	character:SetAttribute("Crouching", false)
	player_movement_service.resync_player(player)
end

function player_movement_service.resync_player(player: Player): boolean
	local character, humanoid, root = get_character_parts(player)
	if not character then
		return false
	end
	local previous_state = movement_states[player]
	local base_hip_height = previous_state and previous_state.base_hip_height
		or math.max(0, humanoid.HipHeight)
	local base_ground_clearance = previous_state and previous_state.base_ground_clearance
		or MovementSimulation.get_ground_clearance(character, root)
	humanoid.HipHeight = base_hip_height
	character:SetAttribute("Crouching", false)
	lock_native_movement(humanoid)
	claim_network_ownership(root, player)
	movement_states[player] = new_state(
		HttpService:GenerateGUID(false),
		base_hip_height,
		base_ground_clearance,
		root.CFrame
	)
	return true
end

function player_movement_service.recover_player(player: Player): boolean
	local character, _, root = get_character_parts(player)
	if not character then
		return false
	end
	local previous_state = movement_states[player]
	local ground_clearance = previous_state and previous_state.base_ground_clearance
		or MovementSimulation.get_ground_clearance(character, root)
	local look_direction = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	if look_direction.Magnitude <= 0.01 then
		look_direction = Vector3.zAxis
	else
		look_direction = look_direction.Unit
	end
	local raycast_params = make_raycast_params(character)
	local probe_height = math.max(ground_clearance + 2, 5)
	local floor = workspace:Raycast(
		root.Position + Vector3.yAxis * probe_height,
		-Vector3.yAxis * (probe_height + ground_clearance + 8),
		raycast_params
	)
	local recovery_position = root.Position
	if floor and floor.Normal.Y >= 0.35 then
		recovery_position = Vector3.new(root.Position.X, floor.Position.Y + ground_clearance, root.Position.Z)
	end
	local recovery_cframe = CFrame.lookAt(recovery_position, recovery_position + look_direction)
	local root_offset = character:GetPivot():ToObjectSpace(root.CFrame)
	root.Anchored = true
	character:PivotTo(recovery_cframe * root_offset:Inverse())
	for _, descendant in character:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.AssemblyLinearVelocity = Vector3.zero
			descendant.AssemblyAngularVelocity = Vector3.zero
		end
	end
	root.Anchored = false
	return player_movement_service.resync_player(player)
end

local function is_finite_number(value): boolean
	return type(value) == "number"
		and value == value
		and value ~= math.huge
		and value ~= -math.huge
end

local function sanitize_command(state, sequence, delta_time, move_direction, crouching, sprinting, aiming)
	if not is_finite_number(sequence)
		or sequence % 1 ~= 0
		or sequence <= state.last_sequence
		or sequence - state.last_sequence > MovementConfig.MAX_SEQUENCE_GAP
	then
		return nil
	end
	if not is_finite_number(delta_time)
		or delta_time < MovementConfig.MIN_COMMAND_DT
		or delta_time > MovementConfig.MAX_COMMAND_DT
	then
		return nil
	end
	if typeof(move_direction) ~= "Vector3"
		or not is_finite_number(move_direction.X)
		or not is_finite_number(move_direction.Y)
		or not is_finite_number(move_direction.Z)
		or move_direction.Magnitude > 1.05
	then
		return nil
	end
	if type(crouching) ~= "boolean"
		or type(sprinting) ~= "boolean"
		or type(aiming) ~= "boolean"
	then
		return nil
	end
	local next_simulated_time = state.simulated_time + delta_time
	local elapsed = os.clock() - state.started_at
	if next_simulated_time > elapsed + MovementConfig.COMMAND_TIME_GRACE then
		return nil
	end
	return {
		sequence = sequence,
		delta_time = delta_time,
		move_direction = Vector3.new(move_direction.X, 0, move_direction.Z),
		crouching = crouching,
		sprinting = sprinting and not crouching and not aiming,
		aiming = aiming,
		next_simulated_time = next_simulated_time,
	}
end

local function send_snapshot(snapshot_remote: UnreliableRemoteEvent, player: Player, state, root: BasePart)
	state.last_snapshot_at = os.clock()
	snapshot_remote:FireClient(player, {
		generation = state.generation,
		acknowledged_sequence = state.last_sequence,
		cframe = state.authoritative_cframe or root.CFrame,
		vertical_velocity = state.vertical_velocity,
		grounded = state.grounded,
		base_ground_clearance = state.base_ground_clearance,
		horizontal_velocity = state.horizontal_velocity,
		server_time = workspace:GetServerTimeNow(),
	})
end

local function process_command(snapshot_remote, player, sequence, delta_time, move_direction, crouching, sprinting, aiming)
	if player:GetAttribute("ragdolled") == true then
		return
	end
	local state = get_state(player)
	local command = sanitize_command(state, sequence, delta_time, move_direction, crouching, sprinting, aiming)
	local character, humanoid, root = get_character_parts(player)
	if not command or not character then
		if root and os.clock() - state.last_snapshot_at >= 0.1 then
			send_snapshot(snapshot_remote, player, state, root)
		end
		return
	end

	state.last_sequence = command.sequence
	state.simulated_time = command.next_simulated_time
	state.crouching = command.crouching
	state.sprinting = command.sprinting
	state.aiming = command.aiming

	lock_native_movement(humanoid)
	apply_crouch_height(state, character, humanoid)
	apply_crouch_pose(state, character, command.delta_time)
	claim_network_ownership(root, player)
	humanoid:Move(command.move_direction, false)
	local speed = MovementConfig.get_speed(state.crouching, state.sprinting, state.aiming)
	state.base_ground_clearance = state.base_ground_clearance
		or MovementSimulation.get_ground_clearance(character, root)
	local ground_clearance = state.base_ground_clearance
		+ (state.crouching and MovementConfig.CROUCH_HIP_HEIGHT_OFFSET or 0)
	local authoritative_cframe = state.authoritative_cframe or root.CFrame
	local next_cframe, vertical_velocity, grounded = MovementSimulation.step(
		authoritative_cframe,
		root.Size,
		command.move_direction,
		command.delta_time,
		speed,
		state.vertical_velocity,
		state.grounded,
		ground_clearance,
		state.base_ground_clearance,
		make_raycast_params(character)
	)
	state.authoritative_cframe = next_cframe
	state.horizontal_velocity = command.move_direction * speed
	state.vertical_velocity = vertical_velocity
	if (root.Position - next_cframe.Position).Magnitude > MovementConfig.SERVER_HARD_CORRECTION_DISTANCE then
		root.CFrame = next_cframe
		root.AssemblyLinearVelocity = state.horizontal_velocity + Vector3.new(0, vertical_velocity, 0)
	end
	state.grounded = grounded
	if os.clock() - state.last_snapshot_at >= MovementConfig.SERVER_ENFORCEMENT_INTERVAL then
		send_snapshot(snapshot_remote, player, state, root)
	end
end

local function setup_player(ctx, player: Player)
	if player.Character then
		task.defer(configure_character, ctx, player, player.Character)
	end
	player.CharacterAdded:Connect(function(character)
		configure_character(ctx, player, character)
	end)
end

function player_movement_service.setup(ctx)
	ctx.player_movement_service = player_movement_service
	local command_remote = get_or_create_remote(ctx, "MovementCommand", "RemoteEvent")
	local snapshot_remote = get_or_create_remote(ctx, "MovementSnapshot", "UnreliableRemoteEvent")
	command_remote.OnServerEvent:Connect(function(player, sequence, delta_time, move_direction, crouching, sprinting, aiming)
		process_command(snapshot_remote, player, sequence, delta_time, move_direction, crouching, sprinting, aiming)
	end)

	for _, player in ctx.Players:GetPlayers() do
		setup_player(ctx, player)
	end
	ctx.Players.PlayerAdded:Connect(function(player)
		setup_player(ctx, player)
	end)
	ctx.Players.PlayerRemoving:Connect(function(player)
		movement_states[player] = nil
	end)
end

return player_movement_service
