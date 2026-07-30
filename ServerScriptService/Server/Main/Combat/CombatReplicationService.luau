local WeaponReplicationService = require(script.Parent.Parent.WeaponReplicationService)

local CombatReplicationService = {}
CombatReplicationService.__index = CombatReplicationService

function CombatReplicationService.new(event_stream, dependencies)
	local self = setmetatable({
		connections = {},
	}, CombatReplicationService)
	self.connections.weapon_activated = event_stream:subscribe("weapon_activated", function(event)
		WeaponReplicationService.queue_fire(
			dependencies,
			event.actor,
			event.item_id,
			event.origin,
			event.directions,
			event.play_sound
		)
	end)
	return self
end

function CombatReplicationService:destroy()
	for _, connection in self.connections do
		connection.disconnect()
	end
	table.clear(self.connections)
end

return CombatReplicationService
