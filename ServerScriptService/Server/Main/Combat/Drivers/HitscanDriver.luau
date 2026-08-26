local HitscanDriver = {}
HitscanDriver.__index = HitscanDriver

function HitscanDriver.New(execution)
	return setmetatable({
		execution = execution,
	}, HitscanDriver)
end

function HitscanDriver:Validate(actor, action)
	if typeof(action.origin) ~= "Vector3"
		or type(action.directions) ~= "table"
		or #action.directions == 0
		or type(action.config) ~= "table"
	then
		return false, "bad_hitscan_action"
	end
	local character = actor:GetCharacter()
	if not character or not character.Parent then
		return false, "character_unavailable"
	end
	for _, direction in action.directions do
		if typeof(direction) ~= "Vector3" or direction.Magnitude <= 0 then
			return false, "bad_direction"
		end
	end
	action.character = character
	return true, action
end

function HitscanDriver:Activate(actor, action)
	local execution = self.execution
	local attacker = actor:GetEntity()
	local damaged_humanoids = {}
	execution.event_stream:Emit("weapon_activated", {
		actor = attacker,
		item_id = action.item_id,
		origin = action.origin,
		directions = action.directions,
		play_sound = action.play_sound ~= false,
		muzzle_velocity = action.config.muzzle_velocity,
		max_distance = action.config.max_distance,
	})

	local function apply_results(hit_results)
		local applications = execution.damage_resolver.Resolve(
			execution.damage_policy,
			attacker,
			action.origin,
			action.config,
			hit_results,
			damaged_humanoids
		)
		execution.damage_resolver.Apply(
			execution.damage_policy,
			attacker,
			applications,
			action.item_id
		)
		if action.on_applications then
			action.on_applications(applications)
		end
	end

	local hit_results = execution.hit_scan_service.Cast(
		execution.hit_scan_dependencies,
		attacker,
		action.character,
		action.origin,
		action.directions,
		action.config,
		action.fire_time or workspace:GetServerTimeNow(),
		function(late_result)
			apply_results({ late_result })
		end
	)
	apply_results(hit_results)
	return true, {
		hit_count = #hit_results,
	}
end

return HitscanDriver
