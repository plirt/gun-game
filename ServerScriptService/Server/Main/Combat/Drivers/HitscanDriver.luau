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

	local damage_dependencies = {
		npc_hit_data = execution.npc_hit_data,
		GetCombatEntity = function(humanoid)
			return execution.combat_authority:GetCombatEntity(humanoid)
		end,
		CanDamage = function(source, victim)
			return execution.combat_authority:CanDamage(source, victim)
		end,
		RecordDamage = function(source, humanoid)
			execution.combat_authority:RecordDamage(source, humanoid)
		end,
		RecordDeath = function(humanoid)
			execution.combat_authority:RecordDeath(humanoid)
		end,
		RecordLethalShot = function(source, humanoid, application, item_id)
			execution.event_stream:Emit("lethal_hit", {
				actor = source,
				humanoid = humanoid,
				item_id = item_id,
				origin = application.origin,
				position = application.position,
				direction = application.direction,
				damage = application.damage,
			})
		end,
		RecordApplication = function(source, application, item_id, health_before, health_after)
			execution.event_stream:Emit("damage_applied", {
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
	}

	local function apply_results(hit_results)
		local applications = execution.damage_resolver.Resolve(
			damage_dependencies,
			attacker,
			action.origin,
			action.config,
			hit_results,
			damaged_humanoids
		)
		execution.damage_resolver.Apply(
			damage_dependencies,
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
