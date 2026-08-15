local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LoadoutSlots = require(ReplicatedStorage.Modules.Shared.LoadoutSlots)
local GunFireController = require(ReplicatedStorage.Modules.Client.GunFireController)
local LoadoutDeathFlow = require(script.Parent.LoadoutDeathFlow)
local LoadoutMenuController = require(script.Parent.LoadoutMenuController)

local LoadoutController = {}

function LoadoutController.Setup(scope, death_flow_scope, menu_scope)
	local death_flow = LoadoutDeathFlow.Setup(death_flow_scope)
	LoadoutMenuController.Setup(menu_scope)

	local function report_weapon_equipped(gun_id, equipped)
		scope.remotes.WeaponEquip:FireServer(gun_id or "", equipped == true)
		if equipped and scope.player.Character then
			task.defer(death_flow.HideLocalCharacterGun, scope.player.Character)
		end
	end

	local function get_manager(gun_id)
		local cached_manager = scope.managers[gun_id]
		if cached_manager then
			if cached_manager.destroyed or not cached_manager.viewmodel or cached_manager.viewmodel:GetAttribute("destroyed") == true then
				scope.managers[gun_id] = nil
			else
				return cached_manager
			end
		end
		local ok, manager = pcall(function()
			return scope.gun_manager.New(gun_id, scope.weapon_attachments[gun_id], {
				movement_state = scope.movement_state,
				record_replay_shot = scope.RecordReplayShot,
			})
		end)
		if not ok then
			scope.status_message = "Could not equip " .. tostring(gun_id) .. "."
			return nil
		end
		scope.managers[gun_id] = manager
		return manager
	end

	function scope.CleanupCameraViewmodels(keep_viewmodel)
		if scope.gun_manager.CleanupCameraViewmodels then
			scope.gun_manager.CleanupCameraViewmodels(keep_viewmodel)
		end
	end

	function scope.DestroyAllGunManagers()
		if scope.UnequipGrenade then
			scope.UnequipGrenade()
		end
		scope.weapon_swap_token += 1
		scope.equip_request_token += 1
		for gun_id, manager in scope.managers do
			pcall(function()
				manager:Destroy()
			end)
			scope.managers[gun_id] = nil
		end
		scope.CleanupCameraViewmodels()
	end

	function scope.UnequipCurrent()
		if scope.active_utility_id and scope.UnequipGrenade then
			scope.UnequipGrenade()
			return
		end
		scope.weapon_swap_token += 1
		scope.equip_request_token += 1
		if scope.active_gun and scope.active_gun.equipping then
			return
		end
		scope.firing = false
		if scope.active_gun then
			scope.active_gun:SetAiming(false)
			scope.active_gun.trigger_held = false
			if scope.active_gun:Unequip() == false then
				return
			end
		end
		report_weapon_equipped(scope.active_gun_id, false)
		scope.equipped = false
		scope.active_slot = nil
		scope.active_gun_id = nil
		scope.active_gun = nil
		scope.SyncMouse()
		if scope.Render then
			scope.Render()
		end
	end

	scope.weapon_swap_token = 0
	scope.equip_request_token = 0

	local function get_unequip_delay(manager)
		if not manager then
			return 0
		end
		local config = manager.config or {}
		return math.max(config.weapon_swap_delay or config.unequip_time or 0.38, 0.05)
	end

	function scope.CanStartMatch()
		local character = scope.player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		return not scope.ragdolled and not death_flow.IsDeathFadeBlocking() and humanoid ~= nil and humanoid.Health > 0
	end

	function scope.EquipSlot(slot, force)
		if scope.ragdolled then
			scope.status_message = "Cannot equip while ragdolled."
			if scope.Render then
				scope.Render()
			end
			return false
		end
		scope.equip_request_token += 1
		local equip_request_token = scope.equip_request_token
		if not scope.shop_state then
			return false
		end
	local slot_info = LoadoutSlots.Get(slot)
		if not slot_info then
			return false
		end
		if slot_info.category == "utility" then
			local utility_id = scope.shop_state.loadout and scope.shop_state.loadout[slot]
			if not utility_id or utility_id == "" then
				scope.status_message = "Utility slot is empty."
				if scope.Render then
					scope.Render()
				end
				return false
			end
			if not scope.CanStartMatch() or scope.menu_open and not force then
				return false
			end
			scope.pending_utility_slot = slot
			if scope.active_gun then
				local swapping_from_gun = scope.active_gun
				if swapping_from_gun.equipping then
					task.spawn(function()
						while scope.active_gun == swapping_from_gun and swapping_from_gun.equipping and scope.pending_utility_slot == slot do
							scope.RunService.Heartbeat:Wait()
						end
						if scope.active_gun == swapping_from_gun and scope.pending_utility_slot == slot then
							scope.EquipSlot(slot, true)
						end
					end)
					return false
				end
				scope.UnequipCurrent()
				if scope.active_gun then
					scope.pending_utility_slot = nil
					scope.pending_utility_use = false
					return false
				end
				local swap_token = scope.weapon_swap_token
				task.delay(get_unequip_delay(swapping_from_gun), function()
					if scope.weapon_swap_token == swap_token and scope.pending_utility_slot == slot then
						scope.EquipSlot(slot, true)
					end
				end)
				return false
			end
			if utility_id == "GRENADE" and scope.EquipGrenade then
				return scope.EquipGrenade(slot)
			end
			return false
		elseif slot_info.category ~= "firearm" then
			scope.pending_utility_slot = nil
			scope.pending_utility_use = false
			scope.status_message = slot_info.display_name .. " items are not available yet."
			if scope.Render then
				scope.Render()
			end
			return false
		end
		scope.pending_utility_slot = nil
		scope.pending_utility_use = false
		if scope.active_utility_id and scope.UnequipGrenade then
			scope.UnequipGrenade()
		end
		if not scope.CanStartMatch() then
			scope.status_message = scope.ragdolled and "Cannot equip while ragdolled." or "Wait for respawn before equipping."
			if scope.Render then
				scope.Render()
			end
			return false
		end
		if scope.menu_open and not force then
			scope.status_message = "Press START before equipping a weapon."
			if scope.Render then
				scope.Render()
			end
			return false
		end
		if scope.loadout_busy and not force then
			return false
		end
		if not force then
			scope.loadout_busy = true
		end

		local function release_loadout_busy()
			if not force then
				scope.loadout_busy = false
			end
		end
		if not force then
			for _, manager in scope.managers do
				if manager.equipping or manager.unequipping then
					release_loadout_busy()
					return false
				end
			end
		end
		local gun_id = scope.shop_state.loadout and scope.shop_state.loadout[slot]
		if not gun_id or gun_id == "" then
			scope.status_message = "Slot " .. tostring(slot) .. " is empty."
			if scope.Render then
				scope.Render()
			end
			release_loadout_busy()
			return false
		end
		if scope.active_gun and scope.active_gun.equipping and not force then
			release_loadout_busy()
			return false
		end
		if scope.equipped and scope.active_slot == slot and scope.active_gun_id == gun_id then
			release_loadout_busy()
			return true
		end
		local swapping_from_gun = scope.active_gun
		local swapping_from_slot = scope.active_slot
		local swapping_to_different_slot = swapping_from_gun and swapping_from_slot ~= slot
		if swapping_to_different_slot then
			scope.weapon_swap_token += 1
			local swap_token = scope.weapon_swap_token
			swapping_from_gun:SetAiming(false)
			swapping_from_gun.trigger_held = false
			if swapping_from_gun:Unequip() == false then
				release_loadout_busy()
				return false
			end
			scope.firing = false
			report_weapon_equipped(scope.active_gun_id, false)
			scope.managers[scope.active_gun_id] = nil
			scope.equipped = false
			scope.active_slot = nil
			scope.active_gun_id = nil
			scope.active_gun = nil
			scope.SyncMouse()
			if scope.Render then
				scope.Render()
			end
			task.delay(get_unequip_delay(swapping_from_gun), function()
				if scope.weapon_swap_token == swap_token then
					scope.EquipSlot(slot, true)
				end
			end)
			release_loadout_busy()
			return false
		elseif scope.active_gun then
			scope.active_gun:SetAiming(false)
			scope.active_gun:Unequip()
			report_weapon_equipped(scope.active_gun_id, false)
			scope.managers[scope.active_gun_id] = nil
		end
		local manager = get_manager(gun_id)
		if not manager then
			release_loadout_busy()
			return false
		end
		if scope.equip_request_token ~= equip_request_token then
			release_loadout_busy()
			return false
		end
		scope.active_slot = slot
		scope.active_gun_id = gun_id
		scope.active_gun = manager
		scope.equipped = true
		scope.CleanupCameraViewmodels(manager.viewmodel)
		if manager:Equip() == false then
			scope.equipped = false
			scope.active_slot = nil
			scope.active_gun_id = nil
			scope.active_gun = nil
			release_loadout_busy()
			return false
		end
		report_weapon_equipped(gun_id, true)
		scope.SyncMouse()
		if scope.Render then
			scope.Render()
		end
		release_loadout_busy()
		return true
	end

	function scope.StartMatch()
		if not scope.CanStartMatch() then
			scope.status_message = scope.ragdolled and "Cannot start while ragdolled." or "Wait for respawn before starting."
			if scope.Render then
				scope.Render()
			end
			return false
		end
		if scope.ui_flow then
			scope.ui_flow:Set("spawning")
		end
		if not scope.equipped and not scope.EquipSlot(scope.active_slot or 1, true) then
			if scope.ui_flow then
				scope.ui_flow:Set("menu")
			end
			return false
		end
		local ok = pcall(function()
			scope.remotes.MissionStart:InvokeServer("Default")
		end)
		if not ok then
			if scope.ui_flow then
				scope.ui_flow:Set("menu")
			end
			scope.status_message = "Spawn failed. Try again."
			if scope.Render then
				scope.Render()
			end
			return false
		end
		scope.SetMenuOpen(false)
		if scope.ui_flow then
			scope.ui_flow:Set("alive")
		end
		return true
	end

	function scope.RefreshActiveWeapon()
		if not scope.equipped or not scope.active_slot or not scope.shop_state then
			return
		end
		local gun_id = scope.shop_state.loadout and scope.shop_state.loadout[scope.active_slot]
		if gun_id ~= scope.active_gun_id then
			if not gun_id or gun_id == "" then
				scope.UnequipCurrent()
			else
				scope.EquipSlot(scope.active_slot, true)
			end
		end
	end

	function scope.RunFireLoop()
		if scope.fire_loop_running then
			return
		end
		scope.fire_loop_running = true
		while scope.firing and scope.equipped and scope.active_gun and not scope.ragdolled do
			GunFireController.Fire(scope.active_gun)
			task.wait()
		end
		scope.fire_loop_running = false
	end
end
return LoadoutController
