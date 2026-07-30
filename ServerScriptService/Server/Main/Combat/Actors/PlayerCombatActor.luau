local PlayerCombatActor = {}
PlayerCombatActor.__index = PlayerCombatActor

function PlayerCombatActor.new(player, dependencies)
	return setmetatable({
		entity = player,
		dependencies = dependencies,
	}, PlayerCombatActor)
end

function PlayerCombatActor:get_entity()
	return self.entity
end

function PlayerCombatActor:get_character()
	return self.entity.Character
end

function PlayerCombatActor:get_humanoid()
	local character = self:get_character()
	return character and character:FindFirstChildOfClass("Humanoid") or nil
end

function PlayerCombatActor:is_alive()
	local humanoid = self:get_humanoid()
	return humanoid ~= nil and humanoid.Health > 0
end

function PlayerCombatActor:is_blocked()
	return self.entity:GetAttribute("ragdolled") == true
end

function PlayerCombatActor:get_equipped_item()
	return self.dependencies.player_character_weapon_service.get_equipped_gun(self.entity)
end

function PlayerCombatActor:get_attachments(item_id)
	local state = self.dependencies.player_state.ensure_player_state(self.entity)
	return state.attachments[item_id] or {}
end

function PlayerCombatActor:get_origin_part()
	local character = self:get_character()
	if not character then
		return nil
	end
	local head = character:FindFirstChild("Head")
	local root = character:FindFirstChild("HumanoidRootPart")
	return head and head:IsA("BasePart") and head or root
end

return PlayerCombatActor
