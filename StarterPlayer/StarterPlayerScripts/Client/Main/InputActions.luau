local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GunAimController = require(ReplicatedStorage.Modules.Client.GunAimController)
local GunReloadController = require(ReplicatedStorage.Modules.Client.GunReloadController)

local InputActions = {}

function InputActions.GunReadyForActions(scope)
	return not scope.ragdolled and scope.active_gun and (not scope.active_gun.IsActionReady or scope.active_gun:IsActionReady())
end

function InputActions.StopFiring(scope)
	scope.firing = false
	if scope.active_gun then
		scope.active_gun.trigger_held = false
	end
end

function InputActions.Reload(scope)
	if not scope.active_gun then
		return
	end
	InputActions.StopFiring(scope)
	if InputActions.GunReadyForActions(scope) then
	GunReloadController.Reload(scope.active_gun)
	end
end

function InputActions.CommandTarget(scope)
	if InputActions.GunReadyForActions(scope) then
		GunAimController.CommandTargetedNpc(scope.active_gun)
	end
end

function InputActions.BeginFire(scope)
	if scope.pending_utility_slot then
		scope.pending_utility_use = true
		return
	end
	if scope.active_utility_id and scope.UseActiveUtility then
		scope.UseActiveUtility()
		return
	end
	if not InputActions.GunReadyForActions(scope) then
		return
	end
	scope.firing = true
	scope.active_gun.trigger_held = true
	task.spawn(scope.RunFireLoop)
end

function InputActions.EndFire(scope)
	scope.DropDrag()
	InputActions.StopFiring(scope)
end

function InputActions.BeginAim(scope)
	if InputActions.GunReadyForActions(scope) then
		scope.active_gun:SetAiming(true)
	end
end

function InputActions.EndAim(scope)
	if scope.active_gun then
		scope.active_gun:SetAiming(false)
	end
end

function InputActions.WeaponInputAllowed(scope)
	if scope.ui_flow and not scope.ui_flow:CanAcceptWeaponInput() then
		return false
	end
	return not scope.ragdolled and not scope.menu_open and not scope.shop_open and not scope.attachments_open
end

return InputActions
