local PlayerCombatActor = require(script.Parent.Actors.PlayerCombatActor)

local CombatActorRegistry = {}
CombatActorRegistry.__index = CombatActorRegistry

function CombatActorRegistry.New(players, get_equipped_gun, get_attachments)
	return setmetatable({
		players = players,
		get_equipped_gun = get_equipped_gun,
		get_attachments = get_attachments,
		actors = setmetatable({}, { __mode = "k" }),
	}, CombatActorRegistry)
end

function CombatActorRegistry:Register(entity, actor)
	assert(typeof(entity) == "Instance", "entity must be an Instance")
	assert(type(actor) == "table", "actor is required")
	self.actors[entity] = actor
	return actor
end

function CombatActorRegistry:Unregister(entity)
	self.actors[entity] = nil
end

function CombatActorRegistry:Find(entity)
	if typeof(entity) ~= "Instance" then
		return nil
	end
	local actor = self.actors[entity]
	if actor then
		return actor
	end
	if entity:IsA("Player") then
		actor = PlayerCombatActor.New(entity, self.get_equipped_gun, self.get_attachments)
		self.actors[entity] = actor
		return actor
	end
	return nil
end

function CombatActorRegistry:ForEach(callback)
	for _, player in self.players:GetPlayers() do
		self:Find(player)
	end
	for entity, actor in self.actors do
		if entity.Parent then
			callback(actor)
		else
			self.actors[entity] = nil
		end
	end
end

function CombatActorRegistry:ResolveHumanoid(humanoid)
	if not humanoid or not humanoid:IsA("Humanoid") then
		return nil
	end
	local model = humanoid.Parent
	if not model then
		return nil
	end
	local player = self.players:GetPlayerFromCharacter(model)
	return self:Find(player or model)
end

return CombatActorRegistry
