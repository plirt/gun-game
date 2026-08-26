local NpcAgentService = {}

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FixedStepScheduler = require(ReplicatedStorage.Modules.Shared.Framework.FixedStepScheduler)
local NpcCombatActor = require(script.Parent.Parent.Combat.Actors.NpcCombatActor)
local NpcThreatService = require(script.Parent.NpcThreatService)
local NpcAimController = require(script.Parent.NpcAimController)
local NpcAnimationController = require(script.Parent.NpcAnimationController)
local NpcInteractionController = require(script.Parent.NpcInteractionController)
local NpcLineOfSight = require(script.Parent.NpcLineOfSight)
local NpcNavigationController = require(script.Parent.NpcNavigationController)
local NpcRegistry = require(script.Parent.NpcRegistry)
local NpcValues = require(script.Parent.NpcValues)
local NpcWeaponController = require(script.Parent.NpcWeaponController)

type CombatActor = {
	GetEntity: (CombatActor) -> Instance,
	GetCharacter: (CombatActor) -> Model?,
	GetRootPart: (CombatActor) -> BasePart?,
	IsAlive: (CombatActor) -> boolean,
}

export type ActorAccess = {
	can_damage: (Instance, Instance) -> boolean,
	get_objective_position: () -> Vector3?,
	for_each_actor: ((CombatActor) -> ()) -> (),
	register_actor: (Instance, CombatActor) -> CombatActor,
	unregister_actor: (Instance) -> (),
	cancel_actor: (Instance, string) -> (),
}

export type WeaponExecution = {
	guns: Folder,
	gun_configs: Folder,
	find_actor: (Instance) -> CombatActor?,
	activate: (Instance, string, { [string]: any }) -> { ok: boolean, code: string? },
}

local NPC_TYPE_NAME = "npc_type"

local WANDER_RADIUS = 28
local WANDER_REPATH_MIN = 1.8
local WANDER_REPATH_MAX = 3.6

local TARGET_SCAN_INTERVAL = 0.16
local perception_scheduler = FixedStepScheduler.New(TARGET_SCAN_INTERVAL, 8)
local SHOOT_RANGE = 125

local CHASE_DISTANCE = 48
local HOLD_DISTANCE = 24
local RETREAT_DISTANCE = 13
local STRAFE_DISTANCE = 11

local STRAFE_REPATH_MIN = 0.45
local STRAFE_REPATH_MAX = 0.95

local DEFAULT_WALK_SPEED = 16
local DEFAULT_SPRINT_SPEED = 20
local TERRORIST_WALK_SPEED = 13
local TERRORIST_SPRINT_SPEED = 17
local CIVILIAN_WALK_SPEED = 8


local STOPPED_STATES = {
	frightened = true,
	fake_fright = true,
	hands_up = true,
	kneeling = true,
	restrained = true,
	ragdolled = true,
}

local random = Random.new()
local agents = {}
local roam_points = {}

local function refresh_roam_points()
	table.clear(roam_points)
	local folder = workspace:FindFirstChild("PseudoSpawnLocations")
	if not folder then
		return
	end
	for _, instance in folder:GetDescendants() do
		if instance:IsA("BasePart") then
			table.insert(roam_points, instance.Position)
		elseif instance:IsA("Attachment") then
			table.insert(roam_points, instance.WorldPosition)
		end
	end
end

local function normalize_npc_type(npc_type)
	npc_type = string.lower(npc_type or "")

	if npc_type == "" then
		return "default"
	end

	return npc_type
end

local function is_combat_type(npc_type)
	npc_type = normalize_npc_type(npc_type)

	return npc_type == "terrorist" or npc_type == "default"
end

local function is_always_aggressive(agent)
	return normalize_npc_type(agent.npc_type) == "default"
end

local function get_walk_speed(npc_type)
	npc_type = normalize_npc_type(npc_type)

	if npc_type == "default" then
		return DEFAULT_WALK_SPEED
	elseif npc_type == "terrorist" then
		return TERRORIST_WALK_SPEED
	end

	return CIVILIAN_WALK_SPEED
end

local function get_sprint_speed(npc_type)
	npc_type = normalize_npc_type(npc_type)

	if npc_type == "default" then
		return DEFAULT_SPRINT_SPEED
	elseif npc_type == "terrorist" then
		return TERRORIST_SPRINT_SPEED
	end

	return CIVILIAN_WALK_SPEED
end

local function random_wander_point(agent)
	local best_point
	local best_distance = -1
	local attempts = math.min(math.max(#roam_points, 1), 5)
	for _ = 1, attempts do
		local origin = #roam_points > 0 and roam_points[random:NextInteger(1, #roam_points)] or agent.spawn_position
		local radius = random:NextNumber(WANDER_RADIUS * 0.35, WANDER_RADIUS)
		local theta = random:NextNumber(0, math.pi * 2)
		local point = origin + Vector3.new(math.cos(theta) * radius, 0, math.sin(theta) * radius)
		local distance = (point - agent.root.Position).Magnitude
		if distance > best_distance then
			best_point = point
			best_distance = distance
		end
	end
	return best_point or agent.spawn_position
end

local function set_next_wander(agent, now)
	agent.next_wander_at = now + random:NextNumber(WANDER_REPATH_MIN, WANDER_REPATH_MAX)
	agent.wander_position = random_wander_point(agent)
	NpcNavigationController.MoveTo(agent, agent.wander_position, now, false)
end

local function get_alive_target(actor_access, agent)
	local best_root
	local best_score = math.huge
	local best_distance = SHOOT_RANGE
	local fire_origin = NpcWeaponController.GetFireOrigin(agent)

	actor_access.for_each_actor(function(actor)
		local entity = actor:GetEntity()
		local model = actor:GetCharacter()
		if entity == agent.npc or not model or not actor:IsAlive() or not actor_access.can_damage(agent.npc, entity) then
			return
		end
		local root = actor:GetRootPart()
		if not root then
			return
		end
		local distance = (root.Position - agent.root.Position).Magnitude
		if distance > SHOOT_RANGE then
			return
		end
		local visible = NpcWeaponController.IsFireOriginClear(agent, fire_origin)
			and NpcLineOfSight.CanSeeModel(fire_origin, model, { agent.npc, agent.gun }, SHOOT_RANGE)
		local score = distance + (visible and 0 or 80)
		if score < best_score then
			best_root = root
			best_score = score
			best_distance = distance
		end
	end)
	return best_root, best_distance
end

local function has_line_of_sight(agent, target_root)
	local target_model = target_root and target_root.Parent
	local fire_origin = NpcWeaponController.GetFireOrigin(agent)
	if not NpcWeaponController.IsFireOriginClear(agent, fire_origin) then
		return false
	end
	return NpcLineOfSight.CanSeeModel(
		fire_origin,
		target_model,
		{ agent.npc, agent.gun },
		SHOOT_RANGE
	)
end

local function face_target(agent, target_root)
	local target = Vector3.new(target_root.Position.X, agent.root.Position.Y, target_root.Position.Z)
	local delta = target - agent.root.Position

	if delta.Magnitude > 0.1 then
		agent.root.CFrame = CFrame.lookAt(agent.root.Position, agent.root.Position + delta.Unit)
	end
end

local function get_strafe_direction(agent, now)
	if not agent.next_strafe_at or now >= agent.next_strafe_at then
		agent.strafe_side = agent.random:NextInteger(0, 1) == 0 and -1 or 1
		agent.next_strafe_at = now + agent.random:NextNumber(STRAFE_REPATH_MIN, STRAFE_REPATH_MAX)
	end

	return agent.strafe_side or 1
end

local function move_like_player(agent, target_root, distance, now)
	local target_delta = target_root.Position - agent.root.Position
	local flat_delta = Vector3.new(target_delta.X, 0, target_delta.Z)

	if flat_delta.Magnitude <= 0.1 then
		return
	end

	local forward = flat_delta.Unit
	local right = Vector3.new(-forward.Z, 0, forward.X)
	local strafe_side = get_strafe_direction(agent, now)

	if distance > CHASE_DISTANCE then
		agent.humanoid.WalkSpeed = get_sprint_speed(agent.npc_type)
		NpcNavigationController.MoveTo(agent, target_root.Position, now, true)
		return
	end

	agent.humanoid.WalkSpeed = get_walk_speed(agent.npc_type)

	local move_position

	if distance < RETREAT_DISTANCE then
		move_position = agent.root.Position - forward * 10 + right * STRAFE_DISTANCE * strafe_side
	elseif distance < HOLD_DISTANCE then
		move_position = agent.root.Position - forward * 4 + right * STRAFE_DISTANCE * strafe_side
	else
		move_position = target_root.Position + right * STRAFE_DISTANCE * strafe_side
	end

	NpcNavigationController.MoveTo(agent, move_position, now, true)
end

local function update_visual_state(agent, state_name)
	if is_always_aggressive(agent) and state_name ~= "ragdolled" then
		state_name = "hostile"
	end

	if state_name == agent.last_visual_state then
		return
	end

	agent.last_visual_state = state_name

	NpcInteractionController.Update(agent, state_name)
	NpcAnimationController.Update(agent, state_name)

	agent.humanoid.Sit = false
end

local function update_movement(actor_access, agent, now)
	local state_name = NpcThreatService.GetState(agent.npc)
	local stunned = NpcThreatService.IsStunned(agent.npc)

	if is_always_aggressive(agent) and state_name ~= "ragdolled" and not stunned then
		state_name = "hostile"
		NpcThreatService.SetState(agent.npc, "hostile")
	end

	update_visual_state(agent, state_name)

	if stunned or (STOPPED_STATES[state_name] and not is_always_aggressive(agent)) then
		if not agent.was_stopped then
			agent.was_stopped = true
			agent.humanoid.WalkSpeed = 0
			NpcNavigationController.Stop(agent)
		end
		return
	end

	if agent.was_stopped then
		agent.was_stopped = false
		agent.humanoid.WalkSpeed = agent.base_walk_speed
	end

	if state_name == "hostile" and is_combat_type(agent.npc_type) then
		if perception_scheduler:ShouldRun(agent, now)
			or not agent.target_root
			or not agent.target_root.Parent
		then
			agent.target_root = get_alive_target(actor_access, agent)
		end
		local target_root = agent.target_root
		if target_root and target_root.Parent then
			local distance = (target_root.Position - agent.root.Position).Magnitude
			face_target(agent, target_root)
			move_like_player(agent, target_root, distance, now)
			return
		end
	end

	local objective_position = actor_access.get_objective_position()
	if objective_position then
		local objective_distance = (objective_position - agent.root.Position).Magnitude
		if objective_distance > 6 then
			agent.humanoid.WalkSpeed = get_sprint_speed(agent.npc_type)
			NpcNavigationController.MoveTo(agent, objective_position, now, false)
		else
			agent.humanoid.WalkSpeed = get_walk_speed(agent.npc_type)
			NpcNavigationController.Stop(agent)
		end
		return
	end
	if now >= agent.next_wander_at then
		set_next_wander(agent, now)
	elseif agent.wander_position then
		NpcNavigationController.MoveTo(agent, agent.wander_position, now, false)
	end
end

local function update_combat(actor_access, weapon_execution, agent, now)
	if not is_combat_type(agent.npc_type) or NpcThreatService.IsStunned(agent.npc) then
		return
	end

	local state_name = NpcThreatService.GetState(agent.npc)

	if is_always_aggressive(agent) and state_name ~= "ragdolled" then
		state_name = "hostile"
		NpcThreatService.SetState(agent.npc, "hostile")
	end

	if state_name ~= "hostile" then
		return
	end

	NpcWeaponController.Equip(weapon_execution, agent)

	if not agent.gun then
		return
	end

	local target_root = agent.target_root

	if not target_root or not has_line_of_sight(agent, target_root) then
		return
	end

	face_target(agent, target_root)

	if now >= agent.next_shot_at then
		local config = NpcWeaponController.GetConfig(weapon_execution, agent)
		local seconds_per_shot = NpcWeaponController.GetSecondsPerShot(config)
		local reaction_noise = agent.random:NextNumber(0.015, 0.08)

		agent.next_shot_at = now + seconds_per_shot + reaction_noise

		NpcWeaponController.Shoot(
			weapon_execution,
			agent,
			target_root,
			NpcAimController.GetDirection(agent, target_root, config)
		)
	end
end

local function setup_agent(actor_access, npc)
	if agents[npc] or not npc:IsA("Model") then
		return
	end

	local humanoid = npc:FindFirstChildWhichIsA("Humanoid")
	local root = npc:FindFirstChild("HumanoidRootPart")

	if not humanoid or not root or not root:IsA("BasePart") then
		return
	end

	local npc_type = normalize_npc_type(NpcValues.ReadString(npc, NPC_TYPE_NAME, "Default"))
	local gun_id = NpcValues.ReadString(npc, "gun_id", "")

	local agent = {
		npc = npc,
		humanoid = humanoid,
		animator = NpcValues.GetOrCreateAnimator(humanoid),
		root = root,
		npc_type = npc_type,
		gun_id = gun_id,
		spawn_position = root.Position,
		next_wander_at = 0,
		next_scan_at = 0,
		next_shot_at = 0,
		base_walk_speed = get_walk_speed(npc_type),
		strafe_side = 1,
		next_strafe_at = 0,
		random = Random.new(math.floor(os.clock() * 1000) + #npc:GetFullName()),
	}

	agents[npc] = agent
	actor_access.register_actor(
		npc,
		NpcCombatActor.New(agent, NpcThreatService.IsStunned, NpcThreatService.GetState)
	)

	humanoid.WalkSpeed = agent.base_walk_speed
	humanoid.AutoRotate = false
	humanoid.Jump = false
	humanoid.JumpPower = 0
	humanoid.JumpHeight = 0
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)

	if is_combat_type(npc_type) then
		NpcThreatService.SetState(npc, "hostile")
	end

	set_next_wander(agent, os.clock())
end

function NpcAgentService.Setup(actor_access: ActorAccess, weapon_execution: WeaponExecution)
	refresh_roam_points()
	NpcRegistry.ObserveAdded(function(npc)
		setup_agent(actor_access, npc)
	end)

	RunService.Heartbeat:Connect(function()
		local now = os.clock()

		for npc, agent in agents do
			if not npc.Parent or agent.humanoid.Health <= 0 then
				NpcAnimationController.Stop(agent)
				NpcNavigationController.Cleanup(agent)
				NpcWeaponController.Cleanup(agent)
				perception_scheduler:Forget(agent)
				actor_access.cancel_actor(npc, "actor_removed")
				actor_access.unregister_actor(npc)
				agents[npc] = nil
			else
				update_movement(actor_access, agent, now)
				update_combat(actor_access, weapon_execution, agent, now)
			end
		end
	end)
end

function NpcAgentService.DropGun(npc, impulse_direction)
	local agent = agents[npc]

	if not agent then
		return false
	end

	return NpcWeaponController.Drop(agent, impulse_direction)
end

function NpcAgentService.GetAgent(npc)
	return agents[npc]
end

return NpcAgentService
