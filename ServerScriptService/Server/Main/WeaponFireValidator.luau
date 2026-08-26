local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ShotPattern = require(ReplicatedStorage.Modules.Shared.ShotPattern)
local ServerConstants = require(script.Parent.ServerConstants)
local WeaponRuntimeStore = require(script.Parent.WeaponRuntimeStore)
local PlayerMovementService = require(script.Parent.PlayerMovementService)
local CombatTypes = require(script.Parent.CombatTypes)

type WeaponConfig = CombatTypes.WeaponConfig
type WeaponRuntimeState = CombatTypes.WeaponRuntimeState

local WeaponFireValidator = {}
local server_random = Random.new()

export type FireValidationResult = {
	ok: boolean,
	code: string?,
	gun_name: string?,
	origin: Vector3?,
	directions: { Vector3 }?,
	character: Model?,
	origin_part: BasePart?,
	config: WeaponConfig?,
	weapon_state: WeaponRuntimeState?,
	spread_heat: number?,
	fire_time: number?,
}

local function reject(code: string): FireValidationResult
	return { ok = false, code = code }
end

local function get_character_origin(player: Player): (Model?, BasePart?)
	local character = player.Character
	if not character then
		return nil, nil
	end
	local humanoid = character:FindFirstChildWhichIsA("Humanoid")
	local head = character:FindFirstChild("Head")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root then
		return nil, nil
	end
	return character, head or root
end

local function is_origin_clear(character: Model, origin_part: BasePart, origin: Vector3): boolean
	local offset = origin - origin_part.Position
	if offset.Magnitude <= 0.05 then
		return true
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	params.IgnoreWater = true
	local result = workspace:Raycast(origin_part.Position, offset, params)
	return not result or result.Distance + 0.1 >= offset.Magnitude
end

local function normalize_direction(direction: unknown): Vector3?
	if typeof(direction) ~= "Vector3" then
		return nil
	end
	if direction.Magnitude < ServerConstants.VALID_DIRECTION_MIN_MAGNITUDE or direction.Magnitude > ServerConstants.VALID_DIRECTION_MAX_MAGNITUDE then
		return nil
	end
	return direction.Unit
end

local function validate_fire_time(fire_time: unknown): number?
	local now = workspace:GetServerTimeNow()
	if type(fire_time) ~= "number" then
		return nil
	end
	if fire_time > now + ServerConstants.LAG_COMPENSATION_FUTURE_GRACE then
		return nil
	end
	if fire_time < now - ServerConstants.LAG_COMPENSATION_MAX_FIRE_AGE_SECONDS then
		return nil
	end
	return fire_time
end

function WeaponFireValidator.Validate(player: Player, gun_name: unknown, origin: unknown, base_direction_payload: unknown, fire_time: unknown): FireValidationResult
	if player:GetAttribute("ragdolled") == true then
		return reject("ragdolled")
	end
	if type(gun_name) ~= "string" or typeof(origin) ~= "Vector3" then
		return reject("bad_request")
	end
	local validated_fire_time = validate_fire_time(fire_time)
	if not validated_fire_time then
		return reject("bad_fire_time")
	end
	local bundle = WeaponRuntimeStore.TryGetBundle(player, gun_name)
	if not bundle then
		return reject("weapon_unavailable")
	end
	local base_direction = normalize_direction(base_direction_payload)
	if not base_direction then
		return reject("bad_direction")
	end
	local character, origin_part = get_character_origin(player)
	if not character or not origin_part then
		return reject("character_unavailable")
	end
	if (origin - origin_part.Position).Magnitude > ServerConstants.MAX_REMOTE_ORIGIN_DISTANCE then
		origin = origin_part.Position
	end
	if not is_origin_clear(character, origin_part, origin) then
		return reject("origin_occluded")
	end
	local now = os.clock()
	local can_fire, reason = WeaponRuntimeStore.CanConsumeFire(bundle.weapon_state, bundle.config, now, ServerConstants.WEAPON_FIRE_RATE_GRACE_MULTIPLIER)
	if not can_fire then
		return reject(reason or "fire_rejected")
	end
	local spread_heat = WeaponRuntimeStore.GetNextSpreadHeat(bundle.weapon_state, bundle.config, now)
	local aiming = PlayerMovementService.IsAiming(player, ServerConstants.WEAPON_AIM_STALE_SECONDS)
	local directions = ShotPattern.BuildWeaponDirections(
		base_direction,
		bundle.config,
		aiming,
		spread_heat,
		server_random
	)
	return {
		ok = true,
		gun_name = gun_name,
		origin = origin,
		directions = directions,
		character = character,
		origin_part = origin_part,
		config = bundle.config,
		weapon_state = bundle.weapon_state,
		spread_heat = spread_heat,
		fire_time = validated_fire_time,
	}
end

return WeaponFireValidator
