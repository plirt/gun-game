local CombatAuthority = {}
CombatAuthority.__index = CombatAuthority

function CombatAuthority.New()
	return setmetatable({
		provider = nil,
		version = 0,
	}, CombatAuthority)
end

function CombatAuthority:Bind(provider)
	assert(type(provider) == "table", "combat provider must be a table")
	assert(type(provider.CanDamage) == "function", "combat provider requires CanDamage")
	self.provider = provider
	self.version += 1
	return self.version
end

function CombatAuthority:CanDamage(attacker, victim): boolean
	if not attacker or not victim or attacker == victim then
		return false
	end
	local provider = self.provider
	return not provider or provider.CanDamage(attacker, victim)
end

function CombatAuthority:GetCombatEntity(humanoid: Humanoid)
	local provider = self.provider
	return provider and provider.GetCombatEntity and provider.GetCombatEntity(humanoid) or nil
end

function CombatAuthority:RecordDamage(attacker, humanoid: Humanoid)
	local provider = self.provider
	if provider and provider.RecordDamage then
		provider.RecordDamage(attacker, humanoid)
	end
end

function CombatAuthority:RecordDeath(humanoid: Humanoid)
	local provider = self.provider
	if provider and provider.RecordDeath then
		provider.RecordDeath(humanoid)
	end
end

function CombatAuthority:GetObjectivePosition(): Vector3?
	local provider = self.provider
	return provider and provider.GetObjectivePosition and provider.GetObjectivePosition() or nil
end

return CombatAuthority
