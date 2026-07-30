local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GunAimController = require(ReplicatedStorage.Modules.Client.GunAimController)
local GunReloadController = require(ReplicatedStorage.Modules.Client.GunReloadController)

local InputActions = {}

function InputActions.gun_ready_for_actions(ctx)
	return not ctx.ragdolled and ctx.active_gun and (not ctx.active_gun.is_action_ready or ctx.active_gun:is_action_ready())
end

function InputActions.stop_firing(ctx)
	ctx.firing = false
	if ctx.active_gun then
		ctx.active_gun.trigger_held = false
	end
end

function InputActions.reload(ctx)
	if not ctx.active_gun then
		return
	end
	InputActions.stop_firing(ctx)
	if InputActions.gun_ready_for_actions(ctx) then
		GunReloadController.reload(ctx.active_gun)
	end
end

function InputActions.command_target(ctx)
	if InputActions.gun_ready_for_actions(ctx) then
		GunAimController.command_targeted_npc(ctx.active_gun)
	end
end

function InputActions.begin_fire(ctx)
	if ctx.pending_utility_slot then
		ctx.pending_utility_use = true
		return
	end
	if ctx.active_utility_id and ctx.use_active_utility then
		ctx.use_active_utility()
		return
	end
	if not InputActions.gun_ready_for_actions(ctx) then
		return
	end
	ctx.firing = true
	ctx.active_gun.trigger_held = true
	task.spawn(ctx.run_fire_loop)
end

function InputActions.end_fire(ctx)
	ctx.drop_drag()
	InputActions.stop_firing(ctx)
end

function InputActions.begin_aim(ctx)
	if InputActions.gun_ready_for_actions(ctx) then
		ctx.active_gun:set_aiming(true)
	end
end

function InputActions.end_aim(ctx)
	if ctx.active_gun then
		ctx.active_gun:set_aiming(false)
	end
end

function InputActions.weapon_input_allowed(ctx)
	if ctx.ui_state_machine and not ctx.ui_state_machine.can_accept_weapon_input(ctx) then
		return false
	end
	return not ctx.ragdolled and not ctx.menu_open and not ctx.shop_open and not ctx.attachments_open
end

return InputActions
