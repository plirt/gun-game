local NpcCombatActor = {}
NpcCombatActor.__index = NpcCombatActor

function NpcCombatActor.new(agent, dependencies)
	return setmetatable({
		entity = agent.npc,
		agent = agent,
		dependencies = dependencies,
	}, NpcCombatActor)
end

function NpcCombatActor:get_entity()
	return self.entity
end

function NpcCombatActor:get_character()
	return self.agent.npc
end

function NpcCombatActor:get_humanoid()
	return self.agent.humanoid
end

function NpcCombatActor:is_alive()
	return self.entity.Parent ~= nil and self.agent.humanoid.Health > 0
end

function NpcCombatActor:is_blocked()
	return self.dependencies.is_stunned(self.entity)
		or self.dependencies.get_state(self.entity) == "ragdolled"
end

function NpcCombatActor:get_equipped_item()
	return self.agent.gun_name or self.agent.gun_id
end

function NpcCombatActor:get_attachments(item_id)
	local attachments = self.agent.attachments
	if type(attachments) == "table" then
		return attachments
	end
	return {}
end

function NpcCombatActor:get_origin_part()
	local head = self.entity:FindFirstChild("Head")
	return head and head:IsA("BasePart") and head or self.agent.root
end

return NpcCombatActor
