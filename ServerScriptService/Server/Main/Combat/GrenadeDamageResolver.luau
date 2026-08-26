local SpawnProtectionService = require(script.Parent.Parent.SpawnProtectionService)
local WeaponDamageResolver = require(script.Parent.Parent.WeaponDamageResolver)

type DamagePolicy = WeaponDamageResolver.DamagePolicy

local GrenadeDamageResolver = {}
GrenadeDamageResolver.__index = GrenadeDamageResolver

local UTILITY_ITEM_ID = "GRENADE"
local EXPLOSION_RADIUS = 20
local MAXIMUM_DAMAGE = 90
local MINIMUM_DAMAGE = 18
local SELF_DAMAGE_MULTIPLIER = 0.65
local EXPLOSION_ORIGIN_LIFT = 0.45
local TARGET_SAMPLE_LIFT = 0.65
local RAGDOLL_DURATION = 1.8
local MINIMUM_KNOCKBACK = 0.55
local MAXIMUM_KNOCKBACK = 1.65

function GrenadeDamageResolver.New(actor_registry, damage_policy: DamagePolicy, damage_service, ragdoll_service)
	return setmetatable({
		actor_registry = actor_registry,
		damage_policy = damage_policy,
		damage_service = damage_service,
		ragdoll_service = ragdoll_service,
	}, GrenadeDamageResolver)
end

local function has_line_of_sight(position, target_model, target_part, grenade, attacker_character)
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

function GrenadeDamageResolver:Apply(attacker, grenade, position)
	local attacker_actor = self.actor_registry:Find(attacker)
	local attacker_character = attacker_actor and attacker_actor:GetCharacter()
	local applications = {}
	self.actor_registry:ForEach(function(actor)
		local target_entity = actor:GetEntity()
		local target_model = actor:GetCharacter()
		local humanoid = actor:GetHumanoid()
		local root = actor:GetRootPart()
		if not target_model or not humanoid or not actor:IsAlive() or not root then
			return
		end
		if SpawnProtectionService.IsProtected(target_model) then
			return
		end
		local distance = (root.Position - position).Magnitude
		if distance > EXPLOSION_RADIUS then
			return
		end
		local is_self_damage = target_entity == attacker
		if not is_self_damage and not self.damage_policy.CanDamage(attacker, target_entity) then
			return
		end
		if not has_line_of_sight(position, target_model, root, grenade, attacker_character) then
			return
		end
		local alpha = 1 - math.clamp(distance / EXPLOSION_RADIUS, 0, 1)
		local damage = MINIMUM_DAMAGE + (MAXIMUM_DAMAGE - MINIMUM_DAMAGE) * alpha
		if is_self_damage then
			damage *= SELF_DAMAGE_MULTIPLIER
		end
		local hit_direction = root.Position - position
		hit_direction = hit_direction.Magnitude > 0.01 and hit_direction.Unit or Vector3.yAxis
		local duration = humanoid.Health <= damage and nil or RAGDOLL_DURATION
		local knockback = MINIMUM_KNOCKBACK + (MAXIMUM_KNOCKBACK - MINIMUM_KNOCKBACK) * alpha
		self.ragdoll_service:Apply(target_model, position, hit_direction, root.Position, duration, knockback)
		table.insert(applications, {
			humanoid = humanoid,
			damage = damage,
			hit_model = target_model,
			origin = position,
			position = root.Position,
			direction = hit_direction,
		})
	end)

	self.damage_service.Apply(self.damage_policy, attacker, applications, UTILITY_ITEM_ID)
	return #applications
end

return GrenadeDamageResolver
