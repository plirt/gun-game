local RagdollService = {}
RagdollService.__index = RagdollService

function RagdollService.New(players, ragdoll_handler, ragdoll_state_remote, get_hit_data, cancel_actor, recover_player)
	return setmetatable({
		players = players,
		ragdoll_handler = ragdoll_handler,
		ragdoll_state_remote = ragdoll_state_remote,
		get_hit_data = get_hit_data,
		cancel_actor = cancel_actor,
		recover_player = recover_player,
		recovery_tokens = setmetatable({}, { __mode = "k" }),
		bound_humanoids = setmetatable({}, { __mode = "k" }),
	}, RagdollService)
end

function RagdollService:_set_player_state(player, ragdolled)
	player:SetAttribute("ragdolled", ragdolled == true)
	self.ragdoll_state_remote:FireClient(player, ragdolled == true)
end

function RagdollService:_set_character_state(character, ragdolled)
	local player = self.players:GetPlayerFromCharacter(character)
	if not player then
		return
	end
	self:_set_player_state(player, ragdolled)
	if ragdolled then
		self.cancel_actor(player, "ragdolled")
	end
end

function RagdollService:Apply(character, source_position, hit_direction, hit_position, duration, multiplier)
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not humanoid then
		return false
	end
	self.recovery_tokens[character] = (self.recovery_tokens[character] or 0) + 1
	local recovery_token = self.recovery_tokens[character]
	local applied
	if self.ragdoll_handler:IsRagdolled(character) then
		applied = self.ragdoll_handler:Knockback(character, source_position, hit_direction, hit_position, multiplier)
	else
		applied = self.ragdoll_handler:Apply(character, source_position, hit_direction, hit_position, multiplier)
		self:_set_character_state(character, true)
	end
	if type(duration) ~= "number" or duration <= 0 or humanoid.Health <= 0 then
		return applied
	end
	task.delay(duration, function()
		if self.recovery_tokens[character] ~= recovery_token or not character.Parent or humanoid.Health <= 0 then
			return
		end
		local removed = self.ragdoll_handler:Remove(character)
		local player = self.players:GetPlayerFromCharacter(character)
		if removed and player then
			self.recover_player(player)
		end
		self:_set_character_state(character, false)
	end)
	return applied
end

function RagdollService:IsRagdolled(character)
	return self.ragdoll_handler:IsRagdolled(character)
end

function RagdollService:_bind_character(character)
	local player = self.players:GetPlayerFromCharacter(character)
	if player then
		self:_set_player_state(player, false)
	end
	self.recovery_tokens[character] = nil
	local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 5)
	if not humanoid or self.bound_humanoids[humanoid] then
		return
	end
	self.bound_humanoids[humanoid] = true
	humanoid.BreakJointsOnDeath = false
	humanoid.RequiresNeck = false
	humanoid.Died:Connect(function()
		local source_position, hit_direction, hit_position = self.get_hit_data(character)
		self:Apply(character, source_position, hit_direction, hit_position, nil, 1)
	end)
end

function RagdollService:_bind_player(player)
	if player.Character then
		self:_bind_character(player.Character)
	end
	player.CharacterAdded:Connect(function(character)
		self:_bind_character(character)
	end)
end

function RagdollService:Start()
	for _, player in self.players:GetPlayers() do
		self:_bind_player(player)
	end
	self.players.PlayerAdded:Connect(function(player)
		self:_bind_player(player)
	end)
end

return RagdollService
