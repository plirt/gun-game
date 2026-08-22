local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UiFlowStateModule = require(script.Parent.UiFlowState)
local WeaponSessionModule = require(script.Parent.WeaponSession)

type MenuView = UiFlowStateModule.MenuView
type WeaponSession = WeaponSessionModule.WeaponSession
type AttachmentPreview = {
	gun_id: string,
	type: string,
	name: string,
}
type UiFlow = {
	SetMenuOpen: (UiFlow, boolean) -> boolean,
	IsMenuOpen: (UiFlow) -> boolean,
	OpenMenuView: (UiFlow, MenuView) -> boolean,
	AreAttachmentsOpen: (UiFlow) -> boolean,
	CloseShop: (UiFlow) -> (),
	CloseAttachments: (UiFlow) -> (),
}
type LoadoutState = {
	GetSnapshot: (LoadoutState) -> { loadout: { [number]: string }? }?,
	SetStatus: (LoadoutState, string) -> (),
	WeaponName: (LoadoutState, string?) -> string,
	Request: (LoadoutState, string?, unknown?) -> (),
}
type DragController = {
	Cancel: (DragController) -> (),
	Clear: (DragController) -> (),
}
export type Dependencies = {
	ui_flow: UiFlow,
	weapon_session: WeaponSession,
	loadout_state: LoadoutState,
	drag_controller: DragController,
	attachment_modifier: { CanAttach: (Instance?, string) -> boolean },
	unequip_utility: () -> (),
	sync_mouse: () -> (),
	render: () -> (),
}

local LoadoutMenuController = {}
LoadoutMenuController.__index = LoadoutMenuController

function LoadoutMenuController.New(dependencies: Dependencies)
	return setmetatable({
		dependencies = dependencies,
		selected_attachment_gun_id = nil,
		selected_attachment_type = nil,
		preview_attachment = nil :: AttachmentPreview?,
	}, LoadoutMenuController)
end

function LoadoutMenuController:Render()
	self.dependencies.render()
end

function LoadoutMenuController:SetSelectedAttachmentGun(gun_id: string?)
	self.selected_attachment_gun_id = gun_id
	self:Render()
end

function LoadoutMenuController:SetSelectedAttachmentType(attachment_type: string?)
	self.selected_attachment_type = attachment_type
	self:Render()
end

function LoadoutMenuController:GetSelectedAttachmentType(): string?
	return self.selected_attachment_type
end

function LoadoutMenuController:SetAttachmentPreview(gun_id, attachment_type, attachment_name)
	self.preview_attachment = {
		gun_id = gun_id,
		type = attachment_type,
		name = attachment_name,
	}
	self:Render()
end

function LoadoutMenuController:ClearAttachmentPreview(gun_id, attachment_type, attachment_name)
	local preview = self.preview_attachment
	if not preview then
		return
	end
	if gun_id and preview.gun_id ~= gun_id then
		return
	end
	if attachment_type and preview.type ~= attachment_type then
		return
	end
	if attachment_name and preview.name ~= attachment_name then
		return
	end
	self.preview_attachment = nil
	self:Render()
end

function LoadoutMenuController:GetAttachmentPreview()
	return self.preview_attachment
end

function LoadoutMenuController:GetSelectedAttachmentGun(): string?
	local weapon_session = self.dependencies.weapon_session
	if self.selected_attachment_gun_id and self.selected_attachment_gun_id ~= "" then
		return self.selected_attachment_gun_id
	end
	local active_gun_id = weapon_session:GetActiveGunId()
	if active_gun_id and active_gun_id ~= "" then
		return active_gun_id
	end
	local snapshot = self.dependencies.loadout_state:GetSnapshot()
	local loadout = snapshot and snapshot.loadout
	if not loadout then
		return nil
	end
	return loadout[1] ~= "" and loadout[1] or loadout[2]
end

function LoadoutMenuController:SetWeaponAttachment(gun_id, attachment_type, attachment_name)
	local dependencies = self.dependencies
	local weapon_session = dependencies.weapon_session
	self:ClearAttachmentPreview(gun_id, attachment_type)
	if not gun_id or gun_id == "" then
		dependencies.loadout_state:SetStatus("Equip or select a gun first.")
		self:Render()
		return
	end

	local gun_model = weapon_session:GetGunModel(gun_id) or ReplicatedStorage.Guns:FindFirstChild(gun_id)
	if attachment_name and attachment_name ~= "" then
		if not dependencies.attachment_modifier.CanAttach(gun_model, attachment_name) then
			dependencies.loadout_state:SetStatus(
				dependencies.loadout_state:WeaponName(gun_id)
					.. " is missing the mount for "
					.. attachment_name
					.. "."
			)
			self:Render()
			return
		end
		if not weapon_session:ConfigureAttachment(gun_id, attachment_type, attachment_name) then
			dependencies.loadout_state:SetStatus(
				dependencies.loadout_state:WeaponName(gun_id)
					.. " is missing the mount for "
					.. attachment_name
					.. "."
			)
			self:Render()
			return
		end
		dependencies.loadout_state:SetStatus(
			attachment_name .. " mounted on " .. dependencies.loadout_state:WeaponName(gun_id) .. "."
		)
	else
		weapon_session:ConfigureAttachment(gun_id, attachment_type, nil)
		dependencies.loadout_state:SetStatus(
			attachment_type .. " removed from " .. dependencies.loadout_state:WeaponName(gun_id) .. "."
		)
	end

	dependencies.loadout_state:Request("SetAttachment", {
		gun_id = gun_id,
		attachment_type = attachment_type,
		attachment_name = attachment_name,
	})
end

function LoadoutMenuController:StopMenuBlockedActions()
	self.dependencies.unequip_utility()
	self.dependencies.weapon_session:StopActiveInput()
end

function LoadoutMenuController:SetMenuOpen(value: boolean)
	local dependencies = self.dependencies
	if not dependencies.ui_flow:SetMenuOpen(value) then
		return
	end
	if dependencies.ui_flow:IsMenuOpen() then
		self:StopMenuBlockedActions()
	else
		self.selected_attachment_gun_id = nil
		self.selected_attachment_type = nil
		self.preview_attachment = nil
		dependencies.drag_controller:Clear()
	end
	dependencies.sync_mouse()
	self:Render()
end

function LoadoutMenuController:OpenMenuView(view: MenuView)
	local dependencies = self.dependencies
	if not dependencies.ui_flow:OpenMenuView(view) then
		return
	end
	if dependencies.ui_flow:AreAttachmentsOpen() then
		self.selected_attachment_gun_id = self:GetSelectedAttachmentGun()
	end
	self:StopMenuBlockedActions()
	dependencies.sync_mouse()
	self:Render()
end

function LoadoutMenuController:SetShopOpen(value: boolean)
	if value == true then
		self:OpenMenuView("inventory")
		return
	end
	self.dependencies.ui_flow:CloseShop()
	self.dependencies.drag_controller:Clear()
	self.dependencies.sync_mouse()
	self:Render()
end

function LoadoutMenuController:SetAttachmentsOpen(value: boolean)
	if value == true then
		self:OpenMenuView("attachments")
		return
	end
	self.dependencies.ui_flow:CloseAttachments()
	self.preview_attachment = nil
	self.dependencies.sync_mouse()
	self:Render()
end

return LoadoutMenuController
