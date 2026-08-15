local RagdollController = {}

local function clear_held_items(scope)
	scope.firing = false
	scope.pending_utility_slot = nil
	scope.pending_utility_use = false
	scope.grenade_throw_pending = false
	if scope.UnequipGrenade then
		scope.UnequipGrenade()
	end
	if scope.active_gun then
		scope.active_gun:SetAiming(false)
		scope.active_gun.trigger_held = false
		scope.active_gun:Unequip()
		scope.remotes.WeaponEquip:FireServer(scope.active_gun_id or "", false)
	end
	scope.equipped = false
	scope.active_slot = nil
	scope.active_gun_id = nil
	scope.active_gun = nil
	scope.active_utility_id = nil
	scope.SyncMouse()
	if scope.Render then
		scope.Render()
	end
end

local function set_ragdolled(scope, value)
	local was_ragdolled = scope.ragdolled == true
	scope.ragdolled = value == true
	if scope.ragdolled == was_ragdolled then
		return
	end
	if scope.ragdolled then
		clear_held_items(scope)
		return
	end
	if scope.Render then
		scope.Render()
	end
	if scope.EquipSlot then
		task.defer(scope.EquipSlot, 1, true)
	end
end

function RagdollController.Setup(scope)
	scope.ragdolled = scope.player:GetAttribute("ragdolled") == true
	scope.player:GetAttributeChangedSignal("ragdolled"):Connect(function()
		set_ragdolled(scope, scope.player:GetAttribute("ragdolled") == true)
	end)
	scope.remotes:WaitForChild("RagdollState").OnClientEvent:Connect(function(ragdolled)
		set_ragdolled(scope, ragdolled == true)
	end)
	scope.player.CharacterAdded:Connect(function()
		set_ragdolled(scope, false)
	end)
end

return RagdollController
