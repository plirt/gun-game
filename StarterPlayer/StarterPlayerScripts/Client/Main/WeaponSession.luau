local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GunStateMachine = require(ReplicatedStorage.Modules.Client.GunStateMachine)

local WeaponSession = {}
WeaponSession.__index = WeaponSession

export type WeaponConfig = {
	weapon_swap_delay: number?,
	unequip_time: number?,
}
export type WeaponManager = {
	destroyed: boolean?,
	viewmodel: Model?,
	gun_model: Model?,
	equipping: boolean?,
	unequipping: boolean?,
	aiming: boolean?,
	reloading: boolean?,
	reload_token: number,
	last_server_weapon_sequence: number?,
	magazine: number?,
	reserve: number?,
	config: WeaponConfig?,
	CanAcceptInput: (WeaponManager) -> boolean,
	Reload: (WeaponManager) -> boolean,
	CommandTarget: (WeaponManager) -> boolean,
	BeginFire: (WeaponManager) -> boolean,
	EndFire: (WeaponManager) -> (),
	BeginAim: (WeaponManager) -> boolean,
	EndAim: (WeaponManager) -> (),
	Equip: (WeaponManager) -> boolean?,
	Unequip: (WeaponManager) -> boolean?,
	SetAttachment: (WeaponManager, string, string) -> boolean,
	RemoveAttachment: (WeaponManager, string) -> (),
	Destroy: (WeaponManager) -> (),
}
export type WeaponSession = typeof(setmetatable({} :: {
	managers: { [string]: WeaponManager },
	weapon_attachments: { [string]: { [string]: string } },
	active_slot: number?,
	active_gun_id: string?,
	active_gun: WeaponManager?,
	active_utility_id: string?,
	pending_utility_slot: number?,
	pending_utility_use: boolean,
	weapon_state_connection: RBXScriptConnection?,
}, WeaponSession))

function WeaponSession.New(): WeaponSession
	return setmetatable({
		managers = {},
		weapon_attachments = {},
		active_slot = nil,
		active_gun_id = nil,
		active_gun = nil,
		active_utility_id = nil,
		pending_utility_slot = nil,
		pending_utility_use = false,
		weapon_state_connection = nil,
	}, WeaponSession)
end

function WeaponSession:GetInputConsumer(): WeaponManager?
	return self.active_gun
end

function WeaponSession:GetActiveGun(): WeaponManager?
	return self.active_gun
end

function WeaponSession:GetActiveGunId(): string?
	return self.active_gun_id
end

function WeaponSession:GetActiveSlot(): number?
	return self.active_slot
end

function WeaponSession:GetActiveUtilityId(): string?
	return self.active_utility_id
end

function WeaponSession:IsEquipped(): boolean
	return self.active_gun ~= nil and self.active_gun_id ~= nil
end

function WeaponSession:SetFirearm(slot: number, gun_id: string, manager: WeaponManager)
	self.active_slot = slot
	self.active_gun_id = gun_id
	self.active_gun = manager
	self.active_utility_id = nil
	self.pending_utility_slot = nil
	self.pending_utility_use = false
end

function WeaponSession:ClearFirearm()
	self.active_slot = nil
	self.active_gun_id = nil
	self.active_gun = nil
end

function WeaponSession:SetUtility(slot: number, utility_id: string)
	self:ClearFirearm()
	self.active_slot = slot
	self.active_utility_id = utility_id
end

function WeaponSession:ClearUtility()
	self.active_utility_id = nil
	if self.active_slot == 3 then
		self.active_slot = nil
	end
end

function WeaponSession:ClearAll()
	self:StopActiveInput()
	self:ClearFirearm()
	self:ClearUtility()
	self:ClearPendingUtility()
end

function WeaponSession:StopActiveInput()
	local active_gun = self.active_gun
	if active_gun then
		active_gun:EndFire()
		active_gun:EndAim()
	end
end

function WeaponSession:GetManager(gun_id: string): WeaponManager?
	return self.managers[gun_id]
end

function WeaponSession:SetManager(gun_id: string, manager: WeaponManager?)
	self.managers[gun_id] = manager
end

function WeaponSession:GetGunModel(gun_id: string): Model?
	local manager = self.managers[gun_id]
	return manager and manager.gun_model or nil
end

function WeaponSession:HasBusyManager(): boolean
	for _, manager in self.managers do
		if manager.equipping or manager.unequipping then
			return true
		end
	end
	return false
end

function WeaponSession:DestroyManagers()
	for gun_id, manager in self.managers do
		local destroyed, destroy_error = pcall(function()
			manager:Destroy()
		end)
		if not destroyed then
			warn(string.format(
				"[WeaponSession] Failed to destroy manager for %s (%s): %s",
				gun_id,
				tostring(manager),
				tostring(destroy_error)
			))
		end
		self.managers[gun_id] = nil
	end
	self:ClearAll()
end

local function copy_attachments(attachments: { [string]: string }?): { [string]: string }
	local copy = {}
	for attachment_type, attachment_name in attachments or {} do
		copy[attachment_type] = attachment_name
	end
	return copy
end

function WeaponSession:GetAttachments(gun_id: string): { [string]: string }
	return copy_attachments(self.weapon_attachments[gun_id])
end

function WeaponSession:SetAttachment(gun_id: string, attachment_type: string, attachment_name: string?)
	local attachments = self.weapon_attachments[gun_id]
	if not attachments then
		attachments = {}
		self.weapon_attachments[gun_id] = attachments
	end
	attachments[attachment_type] = attachment_name
end

function WeaponSession:ConfigureAttachment(gun_id: string, attachment_type: string, attachment_name: string?): boolean
	local manager = self.managers[gun_id]
	if manager then
		if attachment_name and attachment_name ~= "" then
			if not manager:SetAttachment(attachment_type, attachment_name) then
				return false
			end
		else
			manager:RemoveAttachment(attachment_type)
		end
	end
	self:SetAttachment(gun_id, attachment_type, attachment_name)
	return true
end

function WeaponSession:ReplaceWeaponAttachments(attachments: { [string]: { [string]: string } })
	local replacement = {}
	for gun_id, weapon_attachments in attachments do
		replacement[gun_id] = copy_attachments(weapon_attachments)
	end
	self.weapon_attachments = replacement
end

function WeaponSession:SetPendingUtility(slot: number?)
	self.pending_utility_slot = slot
end

function WeaponSession:GetPendingUtilitySlot(): number?
	return self.pending_utility_slot
end

function WeaponSession:SetPendingUtilityUse(value: boolean)
	self.pending_utility_use = value == true
end

function WeaponSession:ConsumePendingUtilityUse(): boolean
	local pending = self.pending_utility_use
	self.pending_utility_use = false
	return pending
end

function WeaponSession:ClearPendingUtility()
	self.pending_utility_slot = nil
	self.pending_utility_use = false
end

function WeaponSession:ApplyAuthoritativeState(payload: unknown)
	if type(payload) ~= "table" or type(payload.gun_name) ~= "string" then
		return
	end
	local manager = self:GetManager(payload.gun_name)
	if not manager or manager.destroyed then
		return
	end
	local sequence = payload.sequence
	if type(sequence) ~= "number" or sequence <= (manager.last_server_weapon_sequence or 0) then
		return
	end
	manager.last_server_weapon_sequence = sequence
	if type(payload.magazine) == "number" then
		manager.magazine = math.max(0, math.floor(payload.magazine))
	end
	if type(payload.reserve) == "number" then
		manager.reserve = math.max(0, math.floor(payload.reserve))
	end
	if payload.reloading ~= true and manager.reloading then
		manager.reload_token += 1
		manager.reloading = false
		GunStateMachine.Set(manager, "idle")
	end
end

function WeaponSession:Start(weapon_state_remote: RemoteEvent)
	if self.weapon_state_connection then
		return
	end
	self.weapon_state_connection = weapon_state_remote.OnClientEvent:Connect(function(payload)
		self:ApplyAuthoritativeState(payload)
	end)
end

function WeaponSession:Destroy()
	if self.weapon_state_connection then
		self.weapon_state_connection:Disconnect()
		self.weapon_state_connection = nil
	end
	self:DestroyManagers()
end

return WeaponSession
