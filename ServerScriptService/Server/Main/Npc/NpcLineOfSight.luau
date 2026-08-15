local NpcLineOfSight = {}

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local NpcRegistry = require(script.Parent.NpcRegistry)
local WeaponMath = require(ReplicatedStorage.Modules.Shared.WeaponMath)

local TARGET_OFFSETS = {
	Vector3.new(0, 1.45, 0),
	Vector3.new(0, 0.55, 0),
	Vector3.new(0, 2.05, 0),
}

local function get_alive_humanoid(model)
	local humanoid = model and model:FindFirstChildWhichIsA("Humanoid")
	if humanoid and humanoid.Health > 0 then
		return humanoid
	end
	return nil
end

local function get_root(model)
	local root = model and model:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

local function make_params(exclude_instances)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude_instances or {}
	params.IgnoreWater = true
	return params
end

local function get_target_points(model)
	local root = get_root(model)
	if not root then
		return {}
	end

	local points = {}
	for _, offset in TARGET_OFFSETS do
		table.insert(points, root.Position + offset)
	end

	local head = model:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		table.insert(points, head.Position)
	end
	return points
end

function NpcLineOfSight.IsNpcModel(model)
	if not model or not model:IsA("Model") then
		return false
	end

	return get_alive_humanoid(model) ~= nil and NpcRegistry.IsManaged(model)
end

function NpcLineOfSight.FindNpcFromInstance(instance)
	if not instance then
		return nil, nil
	end

	local humanoid = WeaponMath.FindHumanoid(instance)
	local model = humanoid and humanoid.Parent
	if NpcLineOfSight.IsNpcModel(model) then
		return model, humanoid
	end
	return nil, nil
end

function NpcLineOfSight.FirstNpcInDirection(origin, direction, range, exclude_instances)
	if typeof(origin) ~= "Vector3" or typeof(direction) ~= "Vector3" or type(range) ~= "number" then
		return nil, nil, nil
	end
	if direction.Magnitude <= 0.01 or range <= 0 then
		return nil, nil, nil
	end

	local result = workspace:Raycast(origin, direction.Unit * range, make_params(exclude_instances))
	if not result then
		return nil, nil, nil
	end

	local npc, humanoid = NpcLineOfSight.FindNpcFromInstance(result.Instance)
	return npc, humanoid, result
end

function NpcLineOfSight.CanSeeModel(origin, target_model, exclude_instances, max_distance)
	if typeof(origin) ~= "Vector3" or not target_model or not target_model:IsA("Model") then
		return false, nil
	end
	if not get_alive_humanoid(target_model) or not get_root(target_model) then
		return false, nil
	end

	local params = make_params(exclude_instances)
	local best_result = nil
	for _, target_position in get_target_points(target_model) do
		local offset = target_position - origin
		local distance = offset.Magnitude
		if distance > 0.01 and (not max_distance or distance <= max_distance) then
			local result = workspace:Raycast(origin, offset, params)
			if result and result.Instance:IsDescendantOf(target_model) then
				return true, result
			end
			best_result = best_result or result
		end
	end
	return false, best_result
end
return NpcLineOfSight

