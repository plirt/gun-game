local RagdollController = {}
RagdollController.__index = RagdollController

local WeaponSessionModule = require(script.Parent.WeaponSession)
type WeaponSession = WeaponSessionModule.WeaponSession

export type Dependencies = {
	player: Player,
	ragdoll_remote: RemoteEvent,
	weapon_equip_remote: RemoteEvent,
	weapon_session: WeaponSession,
	clear_grenade: () -> (),
	equip_default: () -> (),
	sync_mouse: () -> (),
	render: () -> (),
}
export type RagdollController = typeof(setmetatable({} :: {
	dependencies: Dependencies,
	ragdolled: boolean,
	connections: { RBXScriptConnection },
}, RagdollController))

function RagdollController.New(dependencies: Dependencies): RagdollController
	return setmetatable({
		dependencies = dependencies,
		ragdolled = dependencies.player:GetAttribute("ragdolled") == true,
		connections = {},
	}, RagdollController)
end

function RagdollController:IsRagdolled(): boolean
	return self.ragdolled
end

function RagdollController:ClearHeldItems()
	local dependencies = self.dependencies
	dependencies.clear_grenade()
	local active_gun = dependencies.weapon_session:GetActiveGun()
	local active_gun_id = dependencies.weapon_session:GetActiveGunId()
	if active_gun then
		active_gun:EndFire()
		active_gun:EndAim()
		active_gun:Unequip()
		dependencies.weapon_equip_remote:FireServer(active_gun_id or "", false)
	end
	dependencies.weapon_session:ClearAll()
	dependencies.sync_mouse()
	dependencies.render()
end

function RagdollController:SetRagdolled(value: boolean)
	local was_ragdolled = self.ragdolled
	self.ragdolled = value == true
	if self.ragdolled == was_ragdolled then
		return
	end
	if self.ragdolled then
		self:ClearHeldItems()
		return
	end
	self.dependencies.render()
	task.defer(self.dependencies.equip_default)
end

function RagdollController:Start()
	local dependencies = self.dependencies
	table.insert(self.connections, dependencies.player:GetAttributeChangedSignal("ragdolled"):Connect(function()
		self:SetRagdolled(dependencies.player:GetAttribute("ragdolled") == true)
	end))
	table.insert(self.connections, dependencies.ragdoll_remote.OnClientEvent:Connect(function(ragdolled)
		self:SetRagdolled(ragdolled == true)
	end))
	table.insert(self.connections, dependencies.player.CharacterAdded:Connect(function()
		self:SetRagdolled(false)
	end))
end

function RagdollController:Destroy()
	for _, connection in self.connections do
		connection:Disconnect()
	end
	table.clear(self.connections)
end

return RagdollController
