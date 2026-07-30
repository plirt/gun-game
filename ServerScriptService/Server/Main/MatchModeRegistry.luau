local FreeForAll = require(script.Parent.match_modes.FreeForAll)
local KingOfTheHill = require(script.Parent.match_modes.KingOfTheHill)
local TeamDeathMatch = require(script.Parent.match_modes.TeamDeathMatch)

local MatchModeRegistry = {}

local ROUND_SECONDS = 300
local INTERMISSION_SECONDS = 15
local KILL_LIMIT = 30
local HILL_SCORE_LIMIT = 100

local MODES = {
	FreeForAll.create({
		round_seconds = ROUND_SECONDS,
		intermission_seconds = INTERMISSION_SECONDS,
		kill_limit = KILL_LIMIT,
	}),
	TeamDeathMatch.create({
		round_seconds = ROUND_SECONDS,
		intermission_seconds = INTERMISSION_SECONDS,
		kill_limit = KILL_LIMIT,
	}),
	KingOfTheHill.create({
		round_seconds = ROUND_SECONDS,
		intermission_seconds = INTERMISSION_SECONDS,
		score_limit = HILL_SCORE_LIMIT,
	}),
}

local MODULES = {
	[FreeForAll.id] = FreeForAll,
	[KingOfTheHill.id] = KingOfTheHill,
	[TeamDeathMatch.id] = TeamDeathMatch,
}

function MatchModeRegistry.get_modes()
	return MODES
end

function MatchModeRegistry.get_module(mode_id: string)
	return MODULES[mode_id] or FreeForAll
end

function MatchModeRegistry.get_default_mode()
	return MODES[1]
end

function MatchModeRegistry.get_next_mode(mode_index: number)
	local next_index = mode_index + 1
	if next_index > #MODES then
		next_index = 1
	end
	return MODES[next_index], next_index
end

return MatchModeRegistry
