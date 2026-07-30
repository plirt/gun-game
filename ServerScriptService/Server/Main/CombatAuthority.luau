local CombatAuthority = {}
CombatAuthority.__index = CombatAuthority

function CombatAuthority.new()
	return setmetatable({
		provider = nil,
		version = 0,
	}, CombatAuthority)
end

function CombatAuthority:bind(provider)
	assert(type(provider) == "table", "combat provider must be a table")
	assert(type(provider.can_damage) == "function", "combat provider requires can_damage")
	self.provider = provider
	self.version += 1
	return self.version
end

function CombatAuthority:can_damage(attacker, victim): boolean
	if not attacker or not victim or attacker == victim then
		return false
	end
	local provider = self.provider
	return not provider or provider.can_damage(attacker, victim)
end

function CombatAuthority:get_combat_entity(humanoid: Humanoid)
	local provider = self.provider
	return provider and provider.get_combat_entity and provider.get_combat_entity(humanoid) or nil
end

function CombatAuthority:record_damage(attacker, humanoid: Humanoid)
	local provider = self.provider
	if provider and provider.record_damage then
		provider.record_damage(attacker, humanoid)
	end
end

function CombatAuthority:record_death(humanoid: Humanoid)
	local provider = self.provider
	if provider and provider.record_death then
		provider.record_death(humanoid)
	end
end

function CombatAuthority:get_objective_position(): Vector3?
	local provider = self.provider
	return provider and provider.get_objective_position and provider.get_objective_position() or nil
end

return CombatAuthority
