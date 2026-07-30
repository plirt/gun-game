local PlayerSaveQueue = {}

local queued_players: { [Player]: boolean } = {}
local saving_players: { [Player]: boolean } = {}

function PlayerSaveQueue.is_queued(player: Player): boolean
	return queued_players[player] == true
end

function PlayerSaveQueue.enqueue(player: Player)
	queued_players[player] = true
end

function PlayerSaveQueue.clear(player: Player)
	queued_players[player] = nil
end

function PlayerSaveQueue.remove(player: Player)
	queued_players[player] = nil
	saving_players[player] = nil
end

function PlayerSaveQueue.flush(save_callback: (Player) -> boolean)
	for player in queued_players do
		if not saving_players[player] then
			saving_players[player] = true
			local saved = save_callback(player)
			saving_players[player] = nil
			if saved then
				queued_players[player] = nil
			end
		end
	end
end

return PlayerSaveQueue
