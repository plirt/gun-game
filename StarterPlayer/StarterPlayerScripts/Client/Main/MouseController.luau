local MouseController = {}
MouseController.__index = MouseController

local WeaponSessionModule = require(script.Parent.WeaponSession)
local UiFlowStateModule = require(script.Parent.UiFlowState)

type WeaponSession = WeaponSessionModule.WeaponSession
type UiFlowState = UiFlowStateModule.UiFlowState

export type MouseController = typeof(setmetatable({} :: {
	user_input_service: UserInputService,
	run_service: RunService,
	ui_flow: UiFlowState,
	weapon_session: WeaponSession,
	render: () -> (),
	default_mouse_icon_enabled: boolean,
	default_mouse_behavior: Enum.MouseBehavior,
	mouse_unlocked: boolean,
	render_connection: RBXScriptConnection?,
}, MouseController))

function MouseController.New(
	user_input_service: UserInputService,
	run_service: RunService,
	ui_flow: UiFlowState,
	weapon_session: WeaponSession,
	render: () -> ()
): MouseController
	return setmetatable({
		user_input_service = user_input_service,
		run_service = run_service,
		ui_flow = ui_flow,
		weapon_session = weapon_session,
		render = render,
		default_mouse_icon_enabled = user_input_service.MouseIconEnabled,
		default_mouse_behavior = user_input_service.MouseBehavior,
		mouse_unlocked = false,
		render_connection = nil,
	}, MouseController)
end

function MouseController:GetDesiredState(): (Enum.MouseBehavior, boolean)
	if self.ui_flow:IsMenuOpen()
		or self.ui_flow:IsShopOpen()
		or self.ui_flow:AreAttachmentsOpen()
		or self.mouse_unlocked
	then
		return Enum.MouseBehavior.Default, true
	elseif self.weapon_session:IsEquipped() or self.weapon_session:GetActiveUtilityId() then
		return Enum.MouseBehavior.LockCenter, false
	end
	return self.default_mouse_behavior, self.default_mouse_icon_enabled
end

function MouseController:Sync()
	local behavior, icon_enabled = self:GetDesiredState()
	if self.user_input_service.MouseBehavior ~= behavior then
		self.user_input_service.MouseBehavior = behavior
	end
	if self.user_input_service.MouseIconEnabled ~= icon_enabled then
		self.user_input_service.MouseIconEnabled = icon_enabled
	end
end

function MouseController:SetUnlocked(value: boolean)
	self.mouse_unlocked = value == true
	self:Sync()
	self.render()
end

function MouseController:IsUnlocked(): boolean
	return self.mouse_unlocked
end

function MouseController:Start()
	if self.render_connection then
		return
	end
	self.render_connection = self.run_service.RenderStepped:Connect(function()
		if self.ui_flow:IsMenuOpen()
			or self.ui_flow:IsShopOpen()
			or self.ui_flow:AreAttachmentsOpen()
			or self.mouse_unlocked
			or self.weapon_session:IsEquipped()
			or self.weapon_session:GetActiveUtilityId()
		then
			self:Sync()
		end
	end)
end

function MouseController:Destroy()
	if self.render_connection then
		self.render_connection:Disconnect()
		self.render_connection = nil
	end
end

return MouseController
