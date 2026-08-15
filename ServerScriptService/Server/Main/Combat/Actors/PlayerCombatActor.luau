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

function PlayerCombatActor:GetOriginPart()
	local character = self:GetCharacter()
	if not character then
		return nil
	end
	local head = character:FindFirstChild("Head")
	local root = character:FindFirstChild("HumanoidRootPart")
	return head and head:IsA("BasePart") and head or root
end

return PlayerCombatActor
