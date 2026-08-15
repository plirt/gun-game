local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PlayerState = require(script.Parent.PlayerState)
local ServerConstants = require(script.Parent.ServerConstants)
local ThrowableDriver = require(script.Parent.Combat.Drivers.ThrowableDriver)
local NpcRegistry = require(script.Parent.Npc.NpcRegistry)

local GrenadeService = {}

local UTILITY_ITEM_ID = "GRENADE"
local REPLENISH_SECONDS = 1.5
local READY_ATTRIBUTE = "grenade_ready_at"
local FUSE_SECONDS = 3
local THROW_SPEED = 78
local THROW_LIFT = 12
local SPAWN_DISTANCE = 2.4
local EXPLOSION_RADIUS = 20
local MAXIMUM_DAMAGE = 90
local MINIMUM_DAMAGE = 18
local SELF_DAMAGE_MULTIPLIER = 0.65
local EXPLOSION_ORIGIN_LIFT = 0.45
local TARGET_SAMPLE_LIFT = 0.65
local RAGDOLL_DURATION = 1.8
local MINIMUM_KNOCKBACK = 0.55
local MAXIMUM_KNOCKBACK = 1.65
local SHAKE_RADIUS = 90
local EXPLOSION_LIGHT_DURATION = 0.14

local held_grenades = setmetatable({}, { __mode = "k" })
local last_equip_requests = setmetatable({}, { __mode = "k" })
local last_throw_requests = setmetatable({}, { __mode = "k" })
local EQUIP_REQUEST_INTERVAL = ServerConstants.GRENADE_EQUIP_REQUEST_INTERVAL
local THROW_REQUEST_INTERVAL = ServerConstants.GRENADE_THROW_REQUEST_INTERVAL

local function consume_request_budget(bucket, player, interval)
	local now = os.clock()
	if now - (bucket[player] or 0) < interval then
		return false
	end
	bucket[player] = now
	return true
end

local function get_or_create_active_folder()
	local folder = workspace:FindFirstChild("ActiveGrenades")
	if folder and folder:IsA("Folder") then
		return folder
	end
	folder = Instance.new("Folder")
	folder.Name = "ActiveGrenades"
	folder.Parent = workspace
	return folder
end

local function get_template()
	local utility_items = ReplicatedStorage:FindFirstChild("UtilityItems")
	local template = utility_items and utility_items:FindFirstChild("Grenade")
	return template and template:IsA("Model") and template or nil
end

local function remove_held_grenade(player)
	local held = held_grenades[player]
	if held and held.Parent then
		held:Destroy()
	end
	held_grenades[player] = nil
end

local function equip_held_grenade(player)
	remove_held_grenade(player)
	local template = get_template()
	local character = player.Character
	local hand = character and (character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm"))
	if not template or not character or not hand or not hand:IsA("BasePart") then
		return false
	end
	local held = template:Clone()
	held.Name = "HeldGrenade"
	local main = held:FindFirstChild("Grenade")
	if not main or not main:IsA("BasePart") then
		held:Destroy()
		return false
	end
	held.PrimaryPart = main
	for _, descendant in held:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = false
			descendant.CanCollide = false
			descendant.CanTouch = false
			descendant.CanQuery = false
			descendant.Massless = true
		end
	end
	held.Parent = character
	held:PivotTo(hand.CFrame * CFrame.new(0, -0.8, -0.15) * CFrame.Angles(0, 0, math.rad(90)))
	local motor = Instance.new("Motor6D")
	motor.Name = "GrenadeGrip"
	motor.Part0 = hand
	motor.Part1 = main
	motor.C0 = CFrame.new(0, -0.8, -0.15) * CFrame.Angles(0, 0, math.rad(90))
	motor.Parent = hand
	held_grenades[player] = held
	return true
end

local function get_character_parts(player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildWhichIsA("Humanoid")
	local head = character and character:FindFirstChild("Head")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not character or not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return nil
	end
	return character, humanoid, head and head:IsA("BasePart") and head or root, root
end

local function validate_direction(direction)
	if typeof(direction) ~= "Vector3" or direction.Magnitude < 0.95 or direction.Magnitude > 1.05 then
		return nil
	end
	return direction.Unit
end

local function get_spawn_position(character, origin_part, direction)
	local offset = direction * SPAWN_DISTANCE
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	params.IgnoreWater = true
	local result = workspace:Raycast(origin_part.Position, offset, params)
	if result then
		return origin_part.Position + direction * math.max(result.Distance - 0.35, 0)
	end
	return origin_part.Position + offset
end

local function prepare_grenade(template, position, direction)
	local grenade = template:Clone()
	local main = grenade:FindFirstChild("Grenade")
	if not main or not main:IsA("BasePart") then
		grenade:Destroy()
		return nil
	end
	grenade.PrimaryPart = main
	for _, descendant in grenade:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = false
			descendant.CanTouch = false
			descendant.CanQuery = true
			descendant.CanCollide = descendant == main
			descendant.Massless = descendant ~= main
		end
	end
	grenade:PivotTo(CFrame.lookAt(position, position + direction))
	grenade.Parent = get_or_create_active_folder()
	main:SetNetworkOwner(nil)
	main.AssemblyLinearVelocity = direction * THROW_SPEED + Vector3.new(0, THROW_LIFT, 0)
	main.AssemblyAngularVelocity = Vector3.new(8, 11, 6)
	return grenade
end

local function get_target_models(grenade_system)
	local targets = {}
	for _, player in grenade_system.Players:GetPlayers() do
		if player.Character then
			table.insert(targets, {
				entity = player,
				model = player.Character,
			})
		end
	end
	for _, npc in NpcRegistry.GetAll() do
		table.insert(targets, {
			entity = npc,
			model = npc,
		})
	end
	return targets
end

local function has_explosion_line_of_sight(position, target_model, target_part, grenade, attacker_character)
	local origin = position + Vector3.new(0, EXPLOSION_ORIGIN_LIFT, 0)
	local target_position = target_part.Position + Vector3.new(0, TARGET_SAMPLE_LIFT, 0)
	local offset = target_position - origin
	if offset.Magnitude <= 0.1 then
		return true
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { grenade, attacker_character }
	params.IgnoreWater = true
	local result = workspace:Raycast(origin, offset, params)
	return not result or result.Instance:IsDescendantOf(target_model)
end

local function apply_explosion_damage(grenade_system, attacker, grenade, position)
	local attacker_character = attacker.Character
	local applications = {}
	for _, target in get_target_models(grenade_system) do
		local humanoid = target.model:FindFirstChildWhichIsA("Humanoid")
		local root = target.model:FindFirstChild("HumanoidRootPart") or target.model:FindFirstChild("Head")
		if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
			continue
		end
		local distance = (root.Position - position).Magnitude
		if distance > EXPLOSION_RADIUS then
			continue
		end
		local is_self_damage = target.entity == attacker
		if not is_self_damage and not grenade_system.combat_authority:CanDamage(attacker, target.entity) then
			continue
		end
		if not has_explosion_line_of_sight(position, target.model, root, grenade, attacker_character) then
			continue
		end
		local alpha = 1 - math.clamp(distance / EXPLOSION_RADIUS, 0, 1)
		local damage = MINIMUM_DAMAGE + (MAXIMUM_DAMAGE - MINIMUM_DAMAGE) * alpha
		if is_self_damage then
			damage *= SELF_DAMAGE_MULTIPLIER
		end
		local hit_direction = root.Position - position
		hit_direction = hit_direction.Magnitude > 0.01 and hit_direction.Unit or Vector3.yAxis
		local lethal = humanoid.Health <= damage
		local duration = lethal and nil or RAGDOLL_DURATION
		local knockback = MINIMUM_KNOCKBACK + (MAXIMUM_KNOCKBACK - MINIMUM_KNOCKBACK) * alpha
		grenade_system.ragdoll_service.Apply(grenade_system.ragdoll_capabilities, target.model, position, hit_direction, root.Position, duration, knockback)
		table.insert(applications, {
			humanoid = humanoid,
			damage = damage,
			hit_model = target.model,
			origin = position,
			position = root.Position,
			direction = hit_direction,
		})
	end
	local event_stream = grenade_system.combat_event_stream
	grenade_system.combat_damage_service.Apply({
		npc_hit_data = grenade_system.npc_hit_data,
		record_damage = function(source, humanoid)
			grenade_system.combat_authority:RecordDamage(source, humanoid)
		end,
		record_death = function(humanoid)
			grenade_system.combat_authority:RecordDeath(humanoid)
		end,
		record_lethal_shot = function(source, humanoid, application, item_id)
			event_stream:Emit("lethal_hit", {
				actor = source,
				humanoid = humanoid,
				item_id = item_id,
				origin = application.origin,
				position = application.position,
				direction = application.direction,
				damage = application.damage,
			})
		end,
		record_application = function(source, application, item_id, health_before, health_after)
			event_stream:Emit("damage_applied", {
				actor = source,
				humanoid = application.humanoid,
				item_id = item_id,
				origin = application.origin,
				position = application.position,
				direction = application.direction,
				damage = application.damage,
				health_before = health_before,
				health_after = health_after,
			})
		end,
	}, attacker, applications, UTILITY_ITEM_ID)
end

local function emit_explosion_effects(position, grenade)
	local holder = Instance.new("Part")
	holder.Name = "GrenadeExplosion"
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.CastShadow = false
	holder.Transparency = 1
	holder.Size = Vector3.one
	holder.Position = position
	holder.Parent = workspace
	local source_sound = grenade:FindFirstChild("Explosion", true)
	if source_sound and source_sound:IsA("Sound") then
		local sound = source_sound:Clone()
		sound.Parent = holder
		sound:Play()
	end
	local vfx_folder = ReplicatedStorage:FindFirstChild("VFX")
	local template = vfx_folder and vfx_folder:FindFirstChild("Explosion")
	if template and template:IsA("Attachment") then
		local attachment = template:Clone()
		attachment.Parent = holder
		for _, descendant in attachment:GetDescendants() do
			if descendant:IsA("ParticleEmitter") then
				local emit_count = descendant:GetAttribute("EmitCount")
				local emit_delay = descendant:GetAttribute("EmitDelay")
				task.delay(type(emit_delay) == "number" and emit_delay or 0, function()
					if descendant.Parent then
						descendant:Emit(type(emit_count) == "number" and math.max(1, math.floor(emit_count)) or 5)
					end
				end)
			elseif descendant:IsA("Light") then
				descendant.Enabled = true
				task.delay(EXPLOSION_LIGHT_DURATION, function()
					if descendant.Parent then
						descendant.Enabled = false
					end
				end)
			end
		end
	end
	Debris:AddItem(holder, 8)
end

local function detonate(grenade_system, remote, attacker, grenade, event_stream)
	if not grenade.Parent then
		return
	end
	local main = grenade.PrimaryPart
	local position = main and main.Position or grenade:GetPivot().Position
	event_stream:Emit("throwable_detonated", {
		actor = attacker,
		item_id = UTILITY_ITEM_ID,
		position = position,
	})
	apply_explosion_damage(grenade_system, attacker, grenade, position)
	emit_explosion_effects(position, grenade)
	for _, player in grenade_system.Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") and (root.Position - position).Magnitude <= SHAKE_RADIUS then
			remote:FireClient(player, position, SHAKE_RADIUS)
		end
	end
	grenade:Destroy()
end

local function is_available(player)
	local ready_at = player:GetAttribute(READY_ATTRIBUTE)
	return type(ready_at) ~= "number" or workspace:GetServerTimeNow() >= ready_at
end

local function can_throw(grenade_system, player)
	if player:GetAttribute("ragdolled") == true then
		return false, "ragdolled"
	end
	if not is_available(player) then
		return false, "replenishing"
	end
	if not PlayerState.HasItem(player, UTILITY_ITEM_ID) or not PlayerState.IsEquipped(player, UTILITY_ITEM_ID) then
		return false, "invalid_loadout"
	end
	return true
end

local function send_throw_result(remote, player, request_id, success, reason)
	remote:FireClient(player, request_id, success, player:GetAttribute(READY_ATTRIBUTE) or 0, reason)
end

local function execute_throw(grenade_system, explode_remote, player, direction, event_stream)
	local character, _, origin_part = get_character_parts(player)
	local template = get_template()
	if not character or not origin_part or not template then
		return false, "character_unavailable"
	end
	local position = get_spawn_position(character, origin_part, direction)
	local grenade = prepare_grenade(template, position, direction)
	if not grenade then
		return false, "spawn_failed"
	end
	remove_held_grenade(player)
	local ready_at = workspace:GetServerTimeNow() + REPLENISH_SECONDS
	player:SetAttribute(READY_ATTRIBUTE, ready_at)
	event_stream:Emit("throwable_created", {
		actor = player,
		item_id = UTILITY_ITEM_ID,
		position = position,
		direction = direction,
	})
	task.delay(FUSE_SECONDS, detonate, grenade_system, explode_remote, player, grenade, event_stream)
	return true, {
		instance = grenade,
		ready_at = ready_at,
	}
end

function GrenadeService.Setup(grenade_system)
	local event_stream = grenade_system.combat_event_stream
	grenade_system.weapon_driver_registry:Replace("Throwable", ThrowableDriver.New(event_stream))
	local equip_remote = grenade_system.remote_map.GrenadeEquip
	local throw_remote = grenade_system.remote_map.GrenadeThrow
	local throw_result_remote = grenade_system.remote_map.GrenadeThrowResult
	local explode_remote = grenade_system.remote_map.GrenadeExplode
	get_or_create_active_folder()
	equip_remote.OnServerEvent:Connect(function(player, equipped)
		if player:GetAttribute("ragdolled") == true then
			remove_held_grenade(player)
			return
		end
		if equipped ~= true then
			remove_held_grenade(player)
			return
		end
		if not consume_request_budget(last_equip_requests, player, EQUIP_REQUEST_INTERVAL) then
			return
		end
		if is_available(player) and PlayerState.HasItem(player, UTILITY_ITEM_ID) and PlayerState.IsEquipped(player, UTILITY_ITEM_ID) then
			equip_held_grenade(player)
		end
	end)
	throw_remote.OnServerEvent:Connect(function(player, request_id, direction)
		if type(request_id) ~= "number"
			or request_id ~= request_id
			or request_id == math.huge
			or request_id == -math.huge
			or request_id % 1 ~= 0
			or request_id < 1
		then
			return
		end
		if not consume_request_budget(last_throw_requests, player, THROW_REQUEST_INTERVAL) then
			return
		end
		direction = validate_direction(direction)
		if not direction then
			send_throw_result(throw_result_remote, player, request_id, false, "invalid_direction")
			return
		end
		local allowed, reason = can_throw(grenade_system, player)
		if not allowed then
			send_throw_result(throw_result_remote, player, request_id, false, reason)
			return
		end
		local result = grenade_system.combat_pipeline:Activate(player, "Throwable", {
			item_id = UTILITY_ITEM_ID,
			requires_equipped = false,
			direction = direction,
			execute = function(actor, action, stream)
				return execute_throw(grenade_system, explode_remote, player, action.direction, stream)
			end,
		})
		send_throw_result(throw_result_remote, player, request_id, result.ok, result.code)
	end)
	grenade_system.Players.PlayerRemoving:Connect(function(player)
		remove_held_grenade(player)
		last_equip_requests[player] = nil
		last_throw_requests[player] = nil
	end)
end

return GrenadeService
