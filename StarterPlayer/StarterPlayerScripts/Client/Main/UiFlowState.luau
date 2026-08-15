local UiFlowState = {}
UiFlowState.__index = UiFlowState

export type Flow = "first_join" | "menu" | "spawning" | "alive" | "dying" | "dead"
export type MenuView = "shop" | "inventory" | "attachments"
export type Snapshot = {
	flow: Flow,
	menu_open: boolean,
	shop_open: boolean,
	attachments_open: boolean,
	menu_unlocked_by_death: boolean,
	respawn_menu_pending: boolean,
	menu_view: MenuView?,
}
export type UiFlowState = typeof(setmetatable({} :: {
	flow: Flow,
	menu_open: boolean,
	shop_open: boolean,
	attachments_open: boolean,
	menu_unlocked_by_death: boolean,
	respawn_menu_pending: boolean,
	menu_view: string?,
}, UiFlowState))

local ALLOWED_TRANSITIONS: { [Flow]: { [Flow]: boolean } } = {
	first_join = { menu = true, spawning = true },
	menu = { spawning = true, dying = true, alive = true },
	spawning = { alive = true, menu = true, dying = true },
	alive = { dying = true, menu = true },
	dying = { dead = true, menu = true },
	dead = { menu = true, spawning = true },
}

function UiFlowState.New(): UiFlowState
	return setmetatable({
		flow = "first_join",
		menu_open = true,
		shop_open = false,
		attachments_open = false,
		menu_unlocked_by_death = true,
		respawn_menu_pending = false,
		menu_view = nil,
	}, UiFlowState)
end

function UiFlowState:Set(next_flow: Flow): boolean
	local current_flow = self.flow
	if current_flow == next_flow then
		return true
	end
	if not ALLOWED_TRANSITIONS[current_flow] or not ALLOWED_TRANSITIONS[current_flow][next_flow] then
		return false
	end
	self.flow = next_flow
	self.menu_open = next_flow == "first_join" or next_flow == "menu" or next_flow == "dead"
	self.menu_unlocked_by_death = next_flow == "dead" or next_flow == "menu"
	self.respawn_menu_pending = next_flow == "dead"
	if not self.menu_open then
		self.shop_open = false
		self.attachments_open = false
		self.menu_view = nil
	end
	return true
end

function UiFlowState:SetMenuOpen(value: boolean): boolean
	local should_open = value == true
	if should_open and not self.menu_unlocked_by_death then
		return false
	end
	if not self:Set(should_open and "menu" or "alive") then
		return false
	end
	if not should_open then
		self.menu_unlocked_by_death = false
	end
	return true
end

function UiFlowState:OpenMenuView(view: MenuView): boolean
	if not self.menu_unlocked_by_death then
		return false
	end
	self.menu_open = true
	self.menu_view = view
	self.shop_open = view == "shop" or view == "inventory"
	self.attachments_open = view == "attachments"
	return true
end

function UiFlowState:CloseShop()
	self.menu_view = nil
	self.shop_open = false
end

function UiFlowState:CloseAttachments()
	self.menu_view = nil
	self.attachments_open = false
end

function UiFlowState:OpenRespawnMenu()
	self:Set("menu")
	self.menu_unlocked_by_death = true
	self.menu_open = true
	self.menu_view = nil
	self.shop_open = false
	self.attachments_open = false
	self.respawn_menu_pending = false
end

function UiFlowState:SetMenuUnlockedByDeath(value: boolean)
	self.menu_unlocked_by_death = value == true
end

function UiFlowState:SetRespawnMenuPending(value: boolean)
	self.respawn_menu_pending = value == true
end

function UiFlowState:IsMenuOpen(): boolean
	return self.menu_open
end

function UiFlowState:IsShopOpen(): boolean
	return self.shop_open
end

function UiFlowState:AreAttachmentsOpen(): boolean
	return self.attachments_open
end

function UiFlowState:IsMenuUnlockedByDeath(): boolean
	return self.menu_unlocked_by_death
end

function UiFlowState:IsRespawnMenuPending(): boolean
	return self.respawn_menu_pending
end

function UiFlowState:CanAcceptMovementInput(): boolean
	return not self.menu_open and not self.shop_open and not self.attachments_open
end

function UiFlowState:CanAcceptWeaponInput(): boolean
	return self.flow == "alive" and self:CanAcceptMovementInput()
end

function UiFlowState:GetSnapshot(): Snapshot
	return {
		flow = self.flow,
		menu_open = self.menu_open,
		shop_open = self.shop_open,
		attachments_open = self.attachments_open,
		menu_unlocked_by_death = self.menu_unlocked_by_death,
		respawn_menu_pending = self.respawn_menu_pending,
		menu_view = self.menu_view,
	}
end

return UiFlowState
