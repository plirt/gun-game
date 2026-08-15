local LoadoutMenuController = {}

local function render(scope)
	if scope.Render then
		scope.Render()
	end
end

function LoadoutMenuController.Setup(scope)
	function scope.SetSelectedAttachmentGun(gun_id)
		scope.selected_attachment_gun_id = gun_id
		render(scope)
	end

	function scope.SetSelectedAttachmentType(attachment_type)
		scope.selected_attachment_type = attachment_type
		render(scope)
	end

	function scope.SetAttachmentPreview(gun_id, attachment_type, attachment_name)
		scope.preview_attachment = {
			gun_id = gun_id,
			type = attachment_type,
			name = attachment_name,
		}
		render(scope)
	end

	function scope.ClearAttachmentPreview(gun_id, attachment_type, attachment_name)
		local preview = scope.preview_attachment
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
		scope.preview_attachment = nil
		render(scope)
	end

	function scope.GetSelectedAttachmentGun()
		if scope.selected_attachment_gun_id and scope.selected_attachment_gun_id ~= "" then
			return scope.selected_attachment_gun_id
		end
		if scope.active_gun_id and scope.active_gun_id ~= "" then
			return scope.active_gun_id
		end
		local loadout = scope.shop_state and scope.shop_state.loadout
		if not loadout then
			return nil
		end
		return loadout[1] ~= "" and loadout[1] or loadout[2]
	end

	function scope.SetWeaponAttachment(gun_id, attachment_type, attachment_name)
		scope.ClearAttachmentPreview(gun_id, attachment_type)
		if not gun_id or gun_id == "" then
			scope.status_message = "Equip or select a gun first."
			render(scope)
			return
		end

		scope.weapon_attachments[gun_id] = scope.weapon_attachments[gun_id] or {}
		local manager = scope.managers[gun_id]
		local gun_model = manager and manager.gun_model or scope.ReplicatedStorage.Guns:FindFirstChild(gun_id)
		if attachment_name and attachment_name ~= "" then
			if not scope.attachment_modifier.CanAttach(gun_model, attachment_name) then
				scope.status_message = scope.WeaponName(gun_id) .. " is missing the mount for " .. attachment_name .. "."
				render(scope)
				return
			end
			if manager and not manager:SetAttachment(attachment_type, attachment_name) then
				scope.status_message = scope.WeaponName(gun_id) .. " is missing the mount for " .. attachment_name .. "."
				render(scope)
				return
			end
			scope.weapon_attachments[gun_id][attachment_type] = attachment_name
			scope.status_message = attachment_name .. " mounted on " .. scope.WeaponName(gun_id) .. "."
		else
			scope.weapon_attachments[gun_id][attachment_type] = nil
			if manager then
				manager:RemoveAttachment(attachment_type)
			end
			scope.status_message = attachment_type .. " removed from " .. scope.WeaponName(gun_id) .. "."
		end

		if scope.RequestState then
			scope.RequestState("SetAttachment", {
				gun_id = gun_id,
				attachment_type = attachment_type,
				attachment_name = attachment_name,
			})
		else
			render(scope)
		end
	end

	local function stop_menu_blocked_actions()
		if scope.UnequipGrenade then
			scope.UnequipGrenade()
		end
		scope.firing = false
		if scope.active_gun then
			scope.active_gun:SetAiming(false)
			scope.active_gun.trigger_held = false
		end
	end

	function scope.SetMenuOpen(value)
		local should_open = value == true
		if should_open and not scope.menu_unlocked_by_death then
			return
		end
		if scope.ui_flow then
			scope.ui_flow:Set(should_open and "menu" or "alive")
		end
		scope.menu_open = should_open
		if scope.menu_open then
			stop_menu_blocked_actions()
		else
			scope.menu_unlocked_by_death = false
			scope.menu_view = nil
			scope.shop_open = false
			scope.attachments_open = false
			scope.ClearDragGhost()
			scope.dragging = nil
		end
		scope.SyncMouse()
		render(scope)
	end

	function scope.OpenMenuView(view)
		if not scope.menu_unlocked_by_death then
			return
		end
		scope.menu_open = true
		scope.menu_view = view
		scope.shop_open = view == "shop" or view == "inventory"
		scope.attachments_open = view == "attachments"
		if scope.attachments_open then
			scope.selected_attachment_gun_id = scope.GetSelectedAttachmentGun()
		end
		stop_menu_blocked_actions()
		scope.SyncMouse()
		render(scope)
	end

	function scope.SetShopOpen(value)
		if value == true then
			if scope.menu_unlocked_by_death then
				scope.OpenMenuView("inventory")
			end
			return
		end
		scope.menu_view = nil
		scope.shop_open = false
		scope.ClearDragGhost()
		scope.dragging = nil
		scope.SyncMouse()
		render(scope)
	end

	function scope.SetAttachmentsOpen(value)
		if value == true then
			if scope.menu_unlocked_by_death then
				scope.OpenMenuView("attachments")
			end
			return
		end
		scope.menu_view = nil
		scope.attachments_open = false
		scope.preview_attachment = nil
		scope.SyncMouse()
		render(scope)
	end
end

return LoadoutMenuController
