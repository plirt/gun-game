local PlayerCombatActor = {}
PlayerCombatActor.__index = PlayerCombatActor

function PlayerCombatActor.New(player, get_equipped_gun, get_attachments)
	return setmetatable({
		entity = player,
		get_equipped_gun = get_equipped_gun,
		get_attachments_for_player = get_attachments,
	}, PlayerCombatActor)
end

function PlayerCombatActor:GetEntity()
	return self.entity
end

function PlayerCombatActor:GetCharacter()
	return self.entity.Character
end

function PlayerCombatActor:GetHumanoid()
	local character = self:GetCharacter()
	return character and character:FindFirstChildOfClass("Humanoid") or nil
end

function PlayerCombatActor:IsAlive()
	local humanoid = self:GetHumanoid()
	return humanoid ~= nil and humanoid.Health > 0
end

function PlayerCombatActor:IsBlocked()
	return self.entity:GetAttribute("ragdolled") == true
end

function PlayerCombatActor:GetEquippedItem()
	return self.get_equipped_gun(self.entity)
end

function PlayerCombatActor:GetAttachments(item_id)
	return self.get_attachments_for_player(self.entity, item_id)
end

function PlayerCombatActor:GetRootPart()
	local character = self:GetCharacter()
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return root and root:IsA("BasePart") and root or nil
end

function PlayerCombatActor:GetOriginPart()
	local character = self:GetCharacter()
	local head = character and character:FindFirstChild("Head")
	return head and head:IsA("BasePart") and head or self:GetRootPart()
end

return PlayerCombatActor
