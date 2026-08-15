local UiStateMachine = {}
UiStateMachine.__index = UiStateMachine

export type UiFlowState = "first_join" | "menu" | "spawning" | "alive" | "dying" | "dead"

local ALLOWED: { [UiFlowState]: { [UiFlowState]: boolean } } = {
	first_join = { menu = true, spawning = true },
	menu = { spawning = true, dying = true },
	spawning = { alive = true, menu = true, dying = true },
	alive = { dying = true, menu = true },
	dying = { dead = true, menu = true },
	dead = { menu = true, spawning = true },
}

function UiStateMachine.New(state)
	return setmetatable({ state = state }, UiStateMachine)
end

function UiStateMachine:Set(next_state: UiFlowState): boolean
	local state = self.state
	local current_state = state.ui_flow_state or "first_join"
	if current_state == next_state then
		return true
	end
	if not ALLOWED[current_state] or not ALLOWED[current_state][next_state] then
		return false
	end
	state.ui_flow_state = next_state
	state.menu_open = next_state == "first_join" or next_state == "menu" or next_state == "dead"
	state.menu_unlocked_by_death = next_state == "dead" or next_state == "menu"
	state.respawn_menu_pending = next_state == "dead"
	return true
end

function UiStateMachine:CanAcceptWeaponInput(): boolean
	local state = self.state
	return state.ui_flow_state == "alive" and not state.menu_open and not state.shop_open and not state.attachments_open
end

return UiStateMachine
