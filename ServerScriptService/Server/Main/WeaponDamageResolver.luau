local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WeaponDamageResolver = {}

local WeaponMath = require(ReplicatedStorage.Modules.Shared.WeaponMath)
local CombatTypes = require(script.Parent.CombatTypes)
local CombatDamageService = require(script.Parent.Combat.CombatDamageService)

type WeaponConfig = CombatTypes.WeaponConfig
type HitScanResult = CombatTypes.HitScanResult
type ProjectileResult = CombatTypes.ProjectileResult
type DamagedHumanoids = CombatTypes.DamagedHumanoids

export type DamagePolicy = {
	npc_hit_data: { [Model]: {
		origin: Vector3,
		position: Vector3,
		direction: Vector3,
	} },
	GetCombatEntity: (Humanoid) -> Instance?,
	CanDamage: (Instance, Instance) -> boolean,
	RecordDamage: (Instance, Humanoid) -> (),
	RecordDeath: (Humanoid) -> (),
	RecordLethalShot: (Instance, Humanoid, DamageApplication, string?) -> (),
	RecordApplication: ((Instance, DamageApplication, string?, number, number) -> ())?,
}

export type DamageApplication = {
	humanoid: Humanoid,
	damage: number,
	hit_model: Model?,
	origin: Vector3,
	position: Vector3,
	direction: Vector3,
}

local function can_apply_damage(
	damage_policy: DamagePolicy,
	attacker: Instance,
	humanoid: Humanoid?,
	damaged_humanoids: DamagedHumanoids
): boolean
	if not humanoid or humanoid.Health <= 0 or damaged_humanoids[humanoid] then
		return false
	end
	local hit_entity = damage_policy.GetCombatEntity(humanoid)
	return not hit_entity or damage_policy.CanDamage(attacker, hit_entity)
end

local function get_hit_direction(result: ProjectileResult, fallback_direction: Vector3): Vector3
	local velocity = result.velocity
	if typeof(velocity) == "Vector3" and velocity.Magnitude > 0 then
		return velocity.Unit
	end
	if typeof(fallback_direction) == "Vector3" and fallback_direction.Magnitude > 0 then
		return fallback_direction.Unit
	end
	return Vector3.zAxis
end

local function build_damage_application(damage_policy: DamagePolicy, origin: Vector3, config: WeaponConfig, hit_result: HitScanResult, humanoid: Humanoid): DamageApplication
	local result = hit_result.result
	local hit_model = humanoid.Parent
	local direction = get_hit_direction(result, hit_result.direction)
	return {
		humanoid = humanoid,
		damage = WeaponMath.DamageForHit(config, result.hit.Instance, result.distance),
		hit_model = hit_model and hit_model:IsA("Model") and hit_model or nil,
		origin = origin,
		position = result.position,
		direction = direction,
	}
end

function WeaponDamageResolver.Resolve(damage_policy: DamagePolicy, attacker: Instance, origin: Vector3, config: WeaponConfig, hit_results: { HitScanResult }, damaged_humanoids: DamagedHumanoids?): { DamageApplication }
	local applications = {}
	damaged_humanoids = damaged_humanoids or {}
	for _, hit_result in hit_results do
		local result = hit_result.result
		if not result.hit then
			continue
		end
		local humanoid = WeaponMath.FindHumanoid(result.hit.Instance)
		if not can_apply_damage(damage_policy, attacker, humanoid, damaged_humanoids) then
			continue
		end
		if not humanoid then
			continue
		end
		damaged_humanoids[humanoid] = true
		table.insert(applications, build_damage_application(damage_policy, origin, config, hit_result, humanoid))
	end
	return applications
end

function WeaponDamageResolver.Apply(
	damage_policy: DamagePolicy,
	attacker: Instance,
	applications: { DamageApplication },
	gun_name: string?
)
	CombatDamageService.Apply(damage_policy, attacker, applications, gun_name)
end

return WeaponDamageResolver
