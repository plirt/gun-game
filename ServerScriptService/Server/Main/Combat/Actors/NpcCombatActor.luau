local NpcCombatActor = {}
NpcCombatActor.__index = NpcCombatActor

function NpcCombatActor.New(agent, is_stunned, get_state)
	return setmetatable({
		entity = agent.npc,
		agent = agent,
		is_stunned = is_stunned,
		get_state = get_state,
	}, NpcCombatActor)
end

function NpcCombatActor:GetEntity()
	return self.entity
end

function NpcCombatActor:GetCharacter()
	return self.agent.npc
end

function NpcCombatActor:GetHumanoid()
	return self.agent.humanoid
end

function NpcCombatActor:IsAlive()
	return self.entity.Parent ~= nil and self.agent.humanoid.Health > 0
end

function NpcCombatActor:IsBlocked()
	return self.is_stunned(self.entity)
		or self.get_state(self.entity) == "ragdolled"
end

function NpcCombatActor:GetEquippedItem()
	return self.agent.gun_name or self.agent.gun_id
end

function NpcCombatActor:GetAttachments(item_id)
	local attachments = self.agent.attachments
	if type(attachments) == "table" then
		return attachments
	end
	return {}
end

function NpcCombatActor:GetRootPart()
	return self.agent.root
end

function NpcCombatActor:GetOriginPart()
	local head = self.entity:FindFirstChild("Head")
	return head and head:IsA("BasePart") and head or self:GetRootPart()
end

return NpcCombatActor
