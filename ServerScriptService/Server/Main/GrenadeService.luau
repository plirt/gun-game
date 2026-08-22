local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PlayerState = require(script.Parent.PlayerState)
local ServerConstants = require(script.Parent.ServerConstants)
local ThrowableDriver = require(script.Parent.Combat.Drivers.ThrowableDriver)
local SpawnProtectionService = require(script.Parent.SpawnProtectionService)

local GrenadeService = {}

local UTILITY_ITEM_ID = "GRENADE"
local REPLENISH_SECONDS = 1.5
local READY_ATTRIBUTE = "grenade_ready_at"
local FUSE_SECONDS = 3
local THROW_SPEED = 78
local THROW_LIFT = 12
local SPAWN_DISTANCE = 2.4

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
	return character, head and head:IsA("BasePart") and head or root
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

local function detonate(damage_resolver, effects, event_stream, attacker, grenade)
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
	damage_resolver:Apply(attacker, grenade, position)
	effects:Emit(position, grenade)
	grenade:Destroy()
end

local function is_available(player)
	local ready_at = player:GetAttribute(READY_ATTRIBUTE)
	return type(ready_at) ~= "number" or workspace:GetServerTimeNow() >= ready_at
end

local function can_throw(player)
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

local function execute_throw(damage_resolver, effects, player, direction, event_stream)
	local character, origin_part = get_character_parts(player)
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
	task.delay(FUSE_SECONDS, detonate, damage_resolver, effects, event_stream, player, grenade)
	return true, {
		instance = grenade,
		ready_at = ready_at,
	}
end

function GrenadeService.Setup(players, grenade_remotes, combat_pipeline, weapon_driver_registry, event_stream, damage_resolver, effects)
	weapon_driver_registry:Replace("Throwable", ThrowableDriver.New(event_stream))
	get_or_create_active_folder()
	grenade_remotes.GrenadeEquip.OnServerEvent:Connect(function(player, equipped)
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
	grenade_remotes.GrenadeThrow.OnServerEvent:Connect(function(player, request_id, direction)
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
			send_throw_result(grenade_remotes.GrenadeThrowResult, player, request_id, false, "invalid_direction")
			return
		end
		local allowed, reason = can_throw(player)
		if not allowed then
			send_throw_result(grenade_remotes.GrenadeThrowResult, player, request_id, false, reason)
			return
		end
		local result = combat_pipeline:Activate(player, "Throwable", {
			item_id = UTILITY_ITEM_ID,
			requires_equipped = false,
			direction = direction,
			execute = function(_, action, stream)
				return execute_throw(damage_resolver, effects, player, action.direction, stream)
			end,
		})
		if result.ok then
			SpawnProtectionService.RemoveForPlayer(player)
		end
		send_throw_result(grenade_remotes.GrenadeThrowResult, player, request_id, result.ok, result.code)
	end)
	players.PlayerRemoving:Connect(function(player)
		remove_held_grenade(player)
		last_equip_requests[player] = nil
		last_throw_requests[player] = nil
	end)
end

return GrenadeService
