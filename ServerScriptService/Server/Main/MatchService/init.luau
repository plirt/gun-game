local MatchService = {}

local MatchModeRegistry = require(script.Parent.MatchModeRegistry)
local ServerConstants = require(script.Parent.ServerConstants)
local MatchReplication = require(script.Parent.MatchReplication)
local MatchTeams = require(script.Parent.MatchTeams)
local NpcRegistry = require(script.Parent.Npc.NpcRegistry)
local BountyTracker = require(script.Components.BountyTracker)
local RewardPolicy = require(script.Components.RewardPolicy)

type PlayerScore = {
	kills: number,
	deaths: number,
	team_id: string?,
}

type TeamWinner = {
	type: string,
	id: string,
	name: string,
	score: number,
}

type Winner = Player | TeamWinner
type WinnerList = { Winner }

local DAMAGE_CREDIT_SECONDS = 8
local DEFAULT_UPDATE_INTERVAL = 5
local OBJECTIVE_UPDATE_INTERVAL = 1
local DAMAGE_ENABLED_PHASES = {
	round = true,
}

local function get_update_interval(match)
	return match and match.objective ~= nil and OBJECTIVE_UPDATE_INTERVAL or DEFAULT_UPDATE_INTERVAL
end

local function get_npc_fill_service(match_runtime)
	return match_runtime.npc_fill_service
end

local mode_rotation = MatchModeRegistry.GetModes()

local state = {
	phase = "intermission",
	mode_index = 0,
	match_id = 0,
	current_match = nil,
	votes = {},
	scores = {},
	team_assignments = {},
	team_scores = {},
	last_damage = {},
	last_broadcast = 0,
	last_vote = {},
	vote_broadcast_queued = false,
	objective_state = nil,
	last_mode_update = 0,
	kill_streaks = {},
	bounty = nil,
}

local bound_humanoids = setmetatable({}, { __mode = "k" })
local resolved_deaths = setmetatable({}, { __mode = "k" })
local rewards = nil
local bounty_tracker = nil

local function is_player(entity)
	return typeof(entity) == "Instance" and entity:IsA("Player")
end

local function is_npc(entity)
	return typeof(entity) == "Instance"
		and entity:IsA("Model")
		and NpcRegistry.IsManaged(entity)
end

local function get_combat_entity(match_runtime, humanoid)
	local model = humanoid and humanoid.Parent
	local player = model and match_runtime.Players:GetPlayerFromCharacter(model)
	if player then
		return player
	end
	if is_npc(model) then
		return model
	end
	return nil
end

local function get_leaderstat(player: Player, name: string): IntValue
	local leaderstats = player:FindFirstChild("leaderstats")
	if not leaderstats then
		leaderstats = Instance.new("Folder")
		leaderstats.Name = "leaderstats"
		leaderstats.Parent = player
	end
	local value = leaderstats:FindFirstChild(name)
	if value and value:IsA("IntValue") then
		return value
	end
	value = Instance.new("IntValue")
	value.Name = name
	value.Parent = leaderstats
	return value
end

local function sync_player_leaderstats(player: Player)
	local score = state.scores[player]
	local kills = get_leaderstat(player, "Kills")
	local deaths = get_leaderstat(player, "Deaths")
	kills.Value = score and score.kills or 0
	deaths.Value = score and score.deaths or 0
end

local function sync_all_leaderstats(match_runtime)
	for _, player in match_runtime.Players:GetPlayers() do
		sync_player_leaderstats(player)
	end
end

local function ensure_score(player: Player): PlayerScore
	local score = state.scores[player]
	if score then
		return score
	end
	score = {
		kills = 0,
		deaths = 0,
		team_id = state.team_assignments[player],
	}
	state.scores[player] = score
	sync_player_leaderstats(player)
	return score
end

local function award_cash(_, player, amount: number, reason: string)
	return rewards:AwardCash(player, amount, reason)
end

local function award_kill_cash(_, killer, victim)
	return rewards:AwardKill(killer, victim)
end

local function reset_scores(match_runtime)
	table.clear(state.scores)
	for _, player in match_runtime.Players:GetPlayers() do
		ensure_score(player)
	end
	sync_all_leaderstats(match_runtime)
end

local function broadcast(match_runtime, winners: WinnerList?)
	MatchReplication.Broadcast(match_runtime.remotes, state, mode_rotation, winners)
end

local function clear_bounty()
	bounty_tracker:Clear()
end

local function reset_bounty_state()
	bounty_tracker:Reset()
end

local function update_bounty_after_death(_, killer, victim)
	bounty_tracker:OnDeath(killer, victim)
end

local function resolve_expired_bounty(_, now: number)
	return bounty_tracker:ResolveExpired(now)
end

local function queue_vote_broadcast(match_runtime)
	if state.vote_broadcast_queued then
		return
	end
	state.vote_broadcast_queued = true
	task.delay(ServerConstants.MATCH_VOTE_UPDATE_INTERVAL, function()
		state.vote_broadcast_queued = false
		if state.phase == "intermission" then
			broadcast(match_runtime)
		end
	end)
end

local function broadcast_to_player(match_runtime, player: Player, winners: WinnerList?)
	MatchReplication.BroadcastToPlayer(match_runtime.remotes, state, mode_rotation, player, winners)
end

local function next_mode()
	state.mode_index += 1
	if state.mode_index > #mode_rotation then
		state.mode_index = 1
	end
	return mode_rotation[state.mode_index]
end

local function get_voted_mode()
	local options = mode_rotation
	if #options == 0 then
		return next_mode()
	end
	local counts = {}
	for _, mode in options do
		counts[mode.id] = 0
	end
	for _, mode_id in state.votes do
		if counts[mode_id] ~= nil then
			counts[mode_id] += 1
		end
	end
	local best_modes = {}
	local best_count = -1
	for _, mode in options do
		local count = counts[mode.id] or 0
		if count > best_count then
			table.clear(best_modes)
			table.insert(best_modes, mode)
			best_count = count
		elseif count == best_count then
			table.insert(best_modes, mode)
		end
	end
	if #best_modes == 0 then
		return next_mode()
	end
	state.mode_index += 1
	if state.mode_index > #best_modes then
		state.mode_index = 1
	end
	return best_modes[state.mode_index]
end

local function reset_vote()
	table.clear(state.votes)
	table.clear(state.last_vote)
	state.vote_broadcast_queued = false
end

local function start_intermission(match_runtime, winners: WinnerList?)
	local previous_match = state.current_match
	if state.phase == "round" and previous_match then
		local previous_mode = MatchModeRegistry.GetModule(previous_match.id)
	if previous_mode.Stop then
		previous_mode.Stop(match_runtime, previous_match)
		end
	end
	get_npc_fill_service(match_runtime).EndRound()

	state.phase = "intermission"
	state.match_id += 1
	state.objective_state = nil
	state.last_mode_update = 0
	reset_vote()
	reset_bounty_state()
	local mode = mode_rotation[state.mode_index + 1] or mode_rotation[1]
	state.current_match = {
		id = mode.id,
		name = mode.name,
		kill_limit = mode.kill_limit,
		score_limit = mode.score_limit or mode.kill_limit,
		objective = mode.objective,
		round_seconds = mode.round_seconds,
		intermission_seconds = mode.intermission_seconds,
		starts_at = os.clock() + mode.intermission_seconds,
		ends_at = 0,
	}
	broadcast(match_runtime, winners)
end

local function start_round(match_runtime)
	local mode = get_voted_mode()
	state.phase = "round"
	state.match_id += 1
	state.objective_state = nil
	state.last_mode_update = os.clock()
	table.clear(state.votes)
	reset_bounty_state()
	state.current_match = {
		id = mode.id,
		name = mode.name,
		kill_limit = mode.kill_limit,
		score_limit = mode.score_limit or mode.kill_limit,
		objective = mode.objective,
		round_seconds = mode.round_seconds,
		intermission_seconds = mode.intermission_seconds,
		starts_at = os.clock(),
		ends_at = os.clock() + mode.round_seconds,
	}
	MatchTeams.AssignRoundTeams(match_runtime.Players, state, mode, MatchModeRegistry)
	reset_scores(match_runtime)

	get_npc_fill_service(match_runtime).StartRound("Default")
	local active_mode = MatchModeRegistry.GetModule(mode.id)
	if active_mode.Start then
		active_mode.Start(match_runtime, state.current_match)
	end
	broadcast(match_runtime)
end

local function on_vote(match_runtime, player: Player, mode_id: any)
	if state.phase ~= "intermission" or type(mode_id) ~= "string" then
		return
	end
	local now = os.clock()
	local last_vote = state.last_vote[player] or 0
	if now - last_vote < ServerConstants.MATCH_VOTE_UPDATE_INTERVAL then
		return
	end
	for _, mode in mode_rotation do
		if mode.id == mode_id then
			state.last_vote[player] = now
			state.votes[player] = mode_id
			queue_vote_broadcast(match_runtime)
			return
		end
	end
end

local function finish_round(match_runtime)
	get_npc_fill_service(match_runtime).EndRound()

	local match = state.current_match
	if not match then
		start_intermission(match_runtime)
		return
	end
	local mode = MatchModeRegistry.GetModule(match.id)
	local winners = mode.GetWinners(state.scores, state.team_scores)
	start_intermission(match_runtime, winners)
end

local function credit_recent_damage(humanoid: Humanoid, attacker)
	state.last_damage[humanoid] = {
		attacker = attacker,
		time = os.clock(),
	}
end

local function consume_recent_damage(humanoid: Humanoid)
	local credit = state.last_damage[humanoid]
	state.last_damage[humanoid] = nil
	if not credit or os.clock() - credit.time > DAMAGE_CREDIT_SECONDS then
		return nil
	end
	if not credit.attacker.Parent then
		return nil
	end
	return credit.attacker
end

local function on_entity_died(match_runtime, victim, humanoid: Humanoid)
	if state.phase ~= "round" or resolved_deaths[humanoid] then
		return
	end
	resolved_deaths[humanoid] = true
	local killer = consume_recent_damage(humanoid)
	local match = state.current_match
	local mode = match and MatchModeRegistry.GetModule(match.id) or MatchModeRegistry.GetModule(MatchModeRegistry.GetDefaultMode().id)
	if is_player(victim) then
		ensure_score(victim)
	mode.ScoreDeath(state.scores, victim)
	end
	if killer and killer ~= victim then
		if is_player(killer) then
			ensure_score(killer)
		end
	mode.ScoreKill(state.scores, state.team_scores, state.team_assignments, killer, victim)
		award_kill_cash(match_runtime, killer, victim)
		if is_player(killer) then
			sync_player_leaderstats(killer)
		end
	end
	update_bounty_after_death(match_runtime, killer, victim)
	if is_player(victim) then
		sync_player_leaderstats(victim)
	elseif is_npc(victim) then
		state.team_assignments[victim] = nil
	get_npc_fill_service(match_runtime).QueueRespawn(victim)
	end
	broadcast(match_runtime)
	if match and mode.ShouldEnd(match, state.scores, state.team_scores) then
		finish_round(match_runtime)
	end
end

local function bind_character(match_runtime, player: Player, character: Model)
	local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 5)
	if not humanoid or not humanoid:IsA("Humanoid") or bound_humanoids[humanoid] then
		return
	end
	bound_humanoids[humanoid] = true
	ensure_score(player)
	humanoid.Died:Connect(function()
		on_entity_died(match_runtime, player, humanoid)
	end)
end

local function bind_npc(match_runtime, npc)
	if not npc:IsA("Model") then
		return
	end
	local humanoid = npc:FindFirstChildOfClass("Humanoid") or npc:WaitForChild("Humanoid", 5)
	if not humanoid or not humanoid:IsA("Humanoid") or bound_humanoids[humanoid] then
		return
	end
	bound_humanoids[humanoid] = true
	MatchTeams.AssignNpcToRound(state, mode_rotation, npc)
	humanoid.Died:Connect(function()
		on_entity_died(match_runtime, npc, humanoid)
	end)
end

function MatchService.RegisterNpc(match_runtime, npc)
	bind_npc(match_runtime, npc)
end

function MatchService.GetCombatEntity(match_runtime, humanoid: Humanoid)
	return get_combat_entity(match_runtime, humanoid)
end

function MatchService.RecordDamage(match_runtime, attacker, humanoid: Humanoid)
	local victim = get_combat_entity(match_runtime, humanoid)
	if not victim or victim == attacker or not MatchService.CanDamage(match_runtime, attacker, victim) then
		return
	end
	credit_recent_damage(humanoid, attacker)
end

function MatchService.RecordDeath(match_runtime, humanoid: Humanoid)
	local victim = get_combat_entity(match_runtime, humanoid)
	if victim then
		on_entity_died(match_runtime, victim, humanoid)
	end
end

function MatchService.CanDamage(match_runtime, attacker, victim): boolean
	if not attacker or not victim or attacker == victim then
		return false
	end
	local match = state.current_match
	if DAMAGE_ENABLED_PHASES[state.phase] ~= true or not match then
		return false
	end
	local mode = MatchModeRegistry.GetModule(match.id)
	if not mode.CanDamage then
		return true
	end
	return mode.CanDamage(state.team_assignments, attacker, victim)
end

function MatchService.IsRoundActive()
	return state.phase == "round" and state.current_match ~= nil
end

function MatchService.GetObjectivePosition()
	local match = state.current_match
	if state.phase ~= "round" or not match or match.objective ~= "hill" then
		return nil
	end
	local objectives = workspace:FindFirstChild("Objectives")
	local hill = objectives and objectives:FindFirstChild("KingOfTheHill")
	return hill and hill:IsA("BasePart") and hill.Position or nil
end

function MatchService.Setup(match_runtime)
	rewards = RewardPolicy.New(
		match_runtime.economy,
		is_player,
		is_npc,
		ServerConstants.KILL_CASH_REWARD,
		ServerConstants.NPC_KILL_CASH_REWARD
	)
		bounty_tracker = BountyTracker.New(state, ServerConstants, is_player, function(player, amount, reason)
		rewards:AwardCash(player, amount, reason)
	end)
	match_runtime.combat_authority:Bind({
		GetCombatEntity = function(humanoid)
			return MatchService.GetCombatEntity(match_runtime, humanoid)
		end,
		CanDamage = function(attacker, victim)
		return MatchService.CanDamage(match_runtime, attacker, victim)
		end,
		RecordDamage = function(attacker, humanoid)
			MatchService.RecordDamage(match_runtime, attacker, humanoid)
		end,
		RecordDeath = function(humanoid)
			MatchService.RecordDeath(match_runtime, humanoid)
		end,
		GetObjectivePosition = MatchService.GetObjectivePosition,
	})
	MatchReplication.GetRemote(match_runtime.remotes, "MatchState")
	MatchReplication.GetRemote(match_runtime.remotes, "MatchVote").OnServerEvent:Connect(function(player, mode_id)
		on_vote(match_runtime, player, mode_id)
	end)
	for _, player in match_runtime.Players:GetPlayers() do
		ensure_score(player)
		if player.Character then
			bind_character(match_runtime, player, player.Character)
		end
	end
	NpcRegistry.ObserveAdded(function(npc)
		bind_npc(match_runtime, npc)
	end)
	match_runtime.Players.PlayerAdded:Connect(function(player)
		MatchTeams.AssignJoiningPlayer(state, mode_rotation, player)
		ensure_score(player)
		player.CharacterAdded:Connect(function(character)
			bind_character(match_runtime, player, character)
		end)
		broadcast_to_player(match_runtime, player)
	end)
	match_runtime.Players.PlayerRemoving:Connect(function(player)
		state.scores[player] = nil
		state.votes[player] = nil
		state.last_vote[player] = nil
		state.team_assignments[player] = nil
		bounty_tracker:OnPlayerRemoving(player)
		state.last_broadcast = 0
		broadcast(match_runtime)
	end)
	start_intermission(match_runtime)
	task.spawn(function()
		while true do
			task.wait(0.25)
			local now = os.clock()
			local match = state.current_match
			if state.phase == "round" and resolve_expired_bounty(match_runtime, now) then
				broadcast(match_runtime)
			end
			if state.phase == "intermission" and match and now >= match.starts_at then
				start_round(match_runtime)
			elseif state.phase == "intermission" and match and now - state.last_broadcast >= get_update_interval(match) then
				broadcast(match_runtime)
			elseif state.phase == "round" and match then
				local mode = MatchModeRegistry.GetModule(match.id)
				local delta_time = math.min(math.max(now - state.last_mode_update, 0), 0.5)
				state.last_mode_update = now
	if mode.Update then
		state.objective_state = mode.Update(match_runtime, match, state.scores, state.team_scores, state.team_assignments, delta_time)
				end
	if mode.ShouldEnd(match, state.scores, state.team_scores) then
					finish_round(match_runtime)
				elseif now - state.last_broadcast >= get_update_interval(match) then
					broadcast(match_runtime)
				end
			end
		end
	end)
end

return MatchService
