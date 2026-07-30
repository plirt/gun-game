local PlayerCombatActor = require(script.Parent.Actors.PlayerCombatActor)

local CombatActorRegistry = {}
CombatActorRegistry.__index = CombatActorRegistry

function CombatActorRegistry.new(dependencies)
	return setmetatable({
		dependencies = dependencies,
		actors = setmetatable({}, { __mode = "k" }),
	}, CombatActorRegistry)
end

function CombatActorRegistry:register(entity, actor)
	assert(typeof(entity) == "Instance", "entity must be an Instance")
	assert(type(actor) == "table", "actor is required")
	self.actors[entity] = actor
	return actor
end

function CombatActorRegistry:unregister(entity)
	self.actors[entity] = nil
end

function CombatActorRegistry:get(entity)
	if typeof(entity) ~= "Instance" then
		return nil
	end
	local actor = self.actors[entity]
	if actor then
		return actor
	end
	if entity:IsA("Player") then
		actor = PlayerCombatActor.new(entity, self.dependencies)
		self.actors[entity] = actor
		return actor
	end
	return nil
end

function CombatActorRegistry:resolve_humanoid(humanoid)
	if not humanoid or not humanoid:IsA("Humanoid") then
		return nil
	end
	local model = humanoid.Parent
	if not model then
		return nil
	end
	local player = self.dependencies.Players:GetPlayerFromCharacter(model)
	return self:get(player or model)
end

return CombatActorRegistry
