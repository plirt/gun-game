local WeaponReplicationService = require(script.Parent.Parent.WeaponReplicationService)

local CombatReplicationService = {}
CombatReplicationService.__index = CombatReplicationService

function CombatReplicationService.New(event_stream, replication_audience)
	local self = setmetatable({
		connections = {},
	}, CombatReplicationService)
	self.connections.weapon_activated = event_stream:Subscribe("weapon_activated", function(event)
		WeaponReplicationService.QueueFire(
			replication_audience,
			event.actor,
			event.item_id,
			event.origin,
			event.directions,
			event.play_sound
		)
	end)
	return self
end

function CombatReplicationService:Destroy()
	for _, connection in self.connections do
		connection.Disconnect()
	end
	table.clear(self.connections)
end

return CombatReplicationService
