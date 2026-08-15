local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LoadoutSlots = require(ReplicatedStorage.Modules.Shared.LoadoutSlots)
local WeaponSessionModule = require(script.Parent.WeaponSession)

type WeaponSession = WeaponSessionModule.WeaponSession
type WeaponManager = WeaponSessionModule.WeaponManager
type LoadoutSnapshot = { loadout: { [number]: string }? }
type LoadoutState = {
	GetSnapshot: (self: unknown) -> LoadoutSnapshot?,
	SetStatus: (self: unknown, string) -> (),
}
type UiFlow = {
	IsMenuOpen: (self: unknown) -> boolean,
	Set: (self: unknown, string) -> boolean,
	SetMenuOpen: (self: unknown, boolean) -> boolean,
}
type GunFactory = {
	Create: (string, { [string]: string }) -> WeaponManager,
	CleanupCameraViewmodels: ((Model?) -> ())?,
}
export type EquipBlockReason = "ragdolled" | "death"
export type Dependencies = {
	gun_factory: GunFactory,
	weapon_session: WeaponSession,
	loadout_state: LoadoutState,
	ui_flow: UiFlow,
	gameplay_policy: {
		GetEquipBlockReason: () -> EquipBlockReason?,
		IsCharacterAlive: () -> boolean,
	},
	utility: {
		Equip: (number) -> boolean,
		Unequip: () -> (),
	},
	report_weapon_equipped: (string?, boolean) -> (),
	start_mission: () -> (),
	sync_mouse: () -> (),
	render: () -> (),
}

local LoadoutController = {}
LoadoutController.__index = LoadoutController

function LoadoutController.New(dependencies: Dependencies)
	return setmetatable({
		dependencies = dependencies,
		weapon_swap_token = 0,
		equip_request_token = 0,
		loadout_busy = false,
	}, LoadoutController)
end

function LoadoutController:ReportWeaponEquipped(gun_id: string?, equipped: boolean)
	self.dependencies.report_weapon_equipped(gun_id, equipped == true)
end

function LoadoutController:GetManager(gun_id: string): WeaponManager?
	local dependencies = self.dependencies
	local weapon_session = dependencies.weapon_session
	local cached_manager = weapon_session:GetManager(gun_id)
	if cached_manager then
		if cached_manager.destroyed
			or not cached_manager.viewmodel
			or cached_manager.viewmodel:GetAttribute("destroyed") == true
		then
			weapon_session:SetManager(gun_id, nil)
		else
			return cached_manager
		end
	end
	local ok, manager = pcall(function()
		return dependencies.gun_factory.Create(gun_id, weapon_session:GetAttachments(gun_id))
	end)
	if not ok then
		dependencies.loadout_state:SetStatus("Could not equip " .. tostring(gun_id) .. ".")
		return nil
	end
	weapon_session:SetManager(gun_id, manager)
	return manager
end

function LoadoutController:CleanupCameraViewmodels(keep_viewmodel: Model?)
	local cleanup = self.dependencies.gun_factory.CleanupCameraViewmodels
	if cleanup then
		cleanup(keep_viewmodel)
	end
end

function LoadoutController:DestroyAllGunManagers()
	local dependencies = self.dependencies
	dependencies.utility.Unequip()
	self.weapon_swap_token += 1
	self.equip_request_token += 1
	dependencies.weapon_session:DestroyManagers()
	self:CleanupCameraViewmodels()
end

function LoadoutController:UnequipCurrent()
	local dependencies = self.dependencies
	local weapon_session = dependencies.weapon_session
	if weapon_session:GetActiveUtilityId() then
		dependencies.utility.Unequip()
		return
	end
	self.weapon_swap_token += 1
	self.equip_request_token += 1
	local active_gun = weapon_session:GetActiveGun()
	if active_gun and active_gun.equipping then
		return
	end
	if active_gun then
		active_gun:EndFire()
		active_gun:EndAim()
		if active_gun:Unequip() == false then
			return
		end
	end
	self:ReportWeaponEquipped(weapon_session:GetActiveGunId(), false)
	weapon_session:ClearFirearm()
	dependencies.sync_mouse()
	dependencies.render()
end

local function get_unequip_delay(manager): number
	if not manager then
		return 0
	end
	local config = manager.config or {}
	return math.max(config.weapon_swap_delay or config.unequip_time or 0.38, 0.05)
end

function LoadoutController:CanStartMatch(): boolean
	local dependencies = self.dependencies
	return dependencies.gameplay_policy.GetEquipBlockReason() == nil and dependencies.gameplay_policy.IsCharacterAlive()
end

function LoadoutController:EquipSlot(slot: number, force: boolean?): boolean
	local dependencies = self.dependencies
	local weapon_session = dependencies.weapon_session
	local loadout_state = dependencies.loadout_state
	if dependencies.gameplay_policy.GetEquipBlockReason() == "ragdolled" then
		loadout_state:SetStatus("Cannot equip while ragdolled.")
		dependencies.render()
		return false
	end
	self.equip_request_token += 1
	local equip_request_token = self.equip_request_token
	local snapshot = loadout_state:GetSnapshot()
	if not snapshot then
		return false
	end
	local slot_info = LoadoutSlots.Get(slot)
	if not slot_info then
		return false
	end
	if slot_info.category == "utility" then
		local utility_id = snapshot.loadout and snapshot.loadout[slot]
		if not utility_id or utility_id == "" then
			loadout_state:SetStatus("Utility slot is empty.")
			dependencies.render()
			return false
		end
		if not self:CanStartMatch() or dependencies.ui_flow:IsMenuOpen() and not force then
			return false
		end
		weapon_session:SetPendingUtility(slot)
		local active_gun = weapon_session:GetActiveGun()
		if active_gun then
			if active_gun.equipping then
				task.spawn(function()
					while weapon_session:GetActiveGun() == active_gun
						and active_gun.equipping
						and weapon_session:GetPendingUtilitySlot() == slot
					do
						task.wait()
					end
					if weapon_session:GetActiveGun() == active_gun
						and weapon_session:GetPendingUtilitySlot() == slot
					then
						self:EquipSlot(slot, true)
					end
				end)
				return false
			end
			self:UnequipCurrent()
			if weapon_session:GetActiveGun() then
				weapon_session:ClearPendingUtility()
				return false
			end
			local swap_token = self.weapon_swap_token
			task.delay(get_unequip_delay(active_gun), function()
				if self.weapon_swap_token == swap_token
					and weapon_session:GetPendingUtilitySlot() == slot
				then
					self:EquipSlot(slot, true)
				end
			end)
			return false
		end
		if utility_id == "GRENADE" then
			return dependencies.utility.Equip(slot)
		end
		return false
	elseif slot_info.category ~= "firearm" then
		weapon_session:ClearPendingUtility()
		loadout_state:SetStatus(slot_info.display_name .. " items are not available yet.")
		dependencies.render()
		return false
	end

	weapon_session:ClearPendingUtility()
	if weapon_session:GetActiveUtilityId() then
		dependencies.utility.Unequip()
	end
	if not self:CanStartMatch() then
		loadout_state:SetStatus(
			dependencies.gameplay_policy.GetEquipBlockReason() == "ragdolled"
				and "Cannot equip while ragdolled."
				or "Wait for respawn before equipping."
		)
		dependencies.render()
		return false
	end
	if dependencies.ui_flow:IsMenuOpen() and not force then
		loadout_state:SetStatus("Press START before equipping a weapon.")
		dependencies.render()
		return false
	end
	if self.loadout_busy and not force then
		return false
	end
	if not force then
		self.loadout_busy = true
	end
	local function release_loadout_busy()
		if not force then
			self.loadout_busy = false
		end
	end
	if not force then
		if weapon_session:HasBusyManager() then
			release_loadout_busy()
			return false
		end
	end

	local gun_id = snapshot.loadout and snapshot.loadout[slot]
	if not gun_id or gun_id == "" then
		loadout_state:SetStatus("Slot " .. tostring(slot) .. " is empty.")
		dependencies.render()
		release_loadout_busy()
		return false
	end
	local active_gun = weapon_session:GetActiveGun()
	if active_gun and active_gun.equipping and not force then
		release_loadout_busy()
		return false
	end
	if weapon_session:IsEquipped()
		and weapon_session:GetActiveSlot() == slot
		and weapon_session:GetActiveGunId() == gun_id
	then
		release_loadout_busy()
		return true
	end

	local swapping_from_gun = active_gun
	local swapping_from_slot = weapon_session:GetActiveSlot()
	if swapping_from_gun and swapping_from_slot ~= slot then
		self.weapon_swap_token += 1
		local swap_token = self.weapon_swap_token
		swapping_from_gun:EndFire()
		swapping_from_gun:EndAim()
		if swapping_from_gun:Unequip() == false then
			release_loadout_busy()
			return false
		end
		local active_gun_id = weapon_session:GetActiveGunId()
		self:ReportWeaponEquipped(active_gun_id, false)
		if active_gun_id then
			weapon_session:SetManager(active_gun_id, nil)
		end
		weapon_session:ClearFirearm()
		dependencies.sync_mouse()
		dependencies.render()
		task.delay(get_unequip_delay(swapping_from_gun), function()
			if self.weapon_swap_token == swap_token then
				self:EquipSlot(slot, true)
			end
		end)
		release_loadout_busy()
		return false
	elseif active_gun then
		active_gun:EndFire()
		active_gun:EndAim()
		active_gun:Unequip()
		local active_gun_id = weapon_session:GetActiveGunId()
		self:ReportWeaponEquipped(active_gun_id, false)
		if active_gun_id then
			weapon_session:SetManager(active_gun_id, nil)
		end
	end

	local manager = self:GetManager(gun_id)
	if not manager then
		release_loadout_busy()
		return false
	end
	if self.equip_request_token ~= equip_request_token then
		release_loadout_busy()
		return false
	end
	weapon_session:SetFirearm(slot, gun_id, manager)
	self:CleanupCameraViewmodels(manager.viewmodel)
	if manager:Equip() == false then
		weapon_session:ClearFirearm()
		release_loadout_busy()
		return false
	end
	self:ReportWeaponEquipped(gun_id, true)
	dependencies.sync_mouse()
	dependencies.render()
	release_loadout_busy()
	return true
end

function LoadoutController:StartMatch(): boolean
	local dependencies = self.dependencies
	if not self:CanStartMatch() then
		dependencies.loadout_state:SetStatus(
			dependencies.gameplay_policy.GetEquipBlockReason() == "ragdolled"
				and "Cannot start while ragdolled."
				or "Wait for respawn before starting."
		)
		dependencies.render()
		return false
	end
	dependencies.ui_flow:Set("spawning")
	if not dependencies.weapon_session:IsEquipped()
		and not self:EquipSlot(dependencies.weapon_session:GetActiveSlot() or 1, true)
	then
		dependencies.ui_flow:Set("menu")
		return false
	end
	local ok = pcall(function()
		dependencies.start_mission()
	end)
	if not ok then
		dependencies.ui_flow:Set("menu")
		dependencies.loadout_state:SetStatus("Spawn failed. Try again.")
		dependencies.render()
		return false
	end
	dependencies.ui_flow:SetMenuOpen(false)
	dependencies.ui_flow:Set("alive")
	dependencies.sync_mouse()
	dependencies.render()
	return true
end

function LoadoutController:RefreshActiveWeapon()
	local dependencies = self.dependencies
	local weapon_session = dependencies.weapon_session
	local snapshot = dependencies.loadout_state:GetSnapshot()
	local active_slot = weapon_session:GetActiveSlot()
	if not weapon_session:IsEquipped() or not active_slot or not snapshot then
		return
	end
	local gun_id = snapshot.loadout and snapshot.loadout[active_slot]
	if gun_id ~= weapon_session:GetActiveGunId() then
		if not gun_id or gun_id == "" then
			self:UnequipCurrent()
		else
			self:EquipSlot(active_slot, true)
		end
	end
end

return LoadoutController
