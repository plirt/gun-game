local RewardPolicy = {}
RewardPolicy.__index = RewardPolicy

export type Economy = {
	AddCash: (self: Economy, player: Player, amount: number, reason: string) -> { success: boolean },
}

function RewardPolicy.New(economy: Economy, is_player: (Instance) -> boolean, is_npc: (Instance) -> boolean, kill_reward: number, npc_kill_reward: number)
	return setmetatable({
		economy = economy,
		is_player = is_player,
		is_npc = is_npc,
		kill_reward = kill_reward,
		npc_kill_reward = npc_kill_reward,
	}, RewardPolicy)
end

function RewardPolicy:AwardCash(player: Player, amount: number, reason: string): boolean
	if not self.is_player(player) then
		return false
	end
	return self.economy:AddCash(player, amount, reason).success
end

function RewardPolicy:AwardKill(killer, victim): boolean
	if not self.is_player(killer) then
		return false
	end
	if self.is_player(victim) then
		return self:AwardCash(killer, self.kill_reward, "KillReward")
	elseif self.is_npc(victim) then
		return self:AwardCash(killer, self.npc_kill_reward, "NpcKillReward")
	end
	return false
end

return RewardPolicy
