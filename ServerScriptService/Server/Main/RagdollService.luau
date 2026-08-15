local RagdollService = {}

local recovery_tokens = setmetatable({}, { __mode = "k" })
local bound_humanoids = setmetatable({}, { __mode = "k" })
local ragdoll_handler
local ragdoll_state_remote

local function set_player_ragdoll_state(player, ragdolled)
	player:SetAttribute("ragdolled", ragdolled == true)
	if ragdoll_state_remote then
		ragdoll_state_remote:FireClient(player, ragdolled == true)
	end
end

local function set_ragdoll_state(ragdoll_runtime, character, ragdolled)
	local player = ragdoll_runtime.Players:GetPlayerFromCharacter(character)
	if not player then
		return
	end
	set_player_ragdoll_state(player, ragdolled)
	if ragdolled then
		ragdoll_runtime.combat_pipeline:CancelActor(player, "ragdolled")
	end
end

local function get_hit_data(ragdoll_runtime, character)
	local hit_data = ragdoll_runtime.npc_hit_data[character]
	if not hit_data then
		return nil, nil, nil
	end
	return hit_data.origin, hit_data.direction, hit_data.position
end

function RagdollService.Apply(ragdoll_runtime, character, source_position, hit_direction, hit_position, duration, multiplier)
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not humanoid or not ragdoll_handler then
		return false
	end
	recovery_tokens[character] = (recovery_tokens[character] or 0) + 1
	local recovery_token = recovery_tokens[character]
	local applied
	if ragdoll_handler:IsRagdolled(character) then
		applied = ragdoll_handler:Knockback(character, source_position, hit_direction, hit_position, multiplier)
	else
		applied = ragdoll_handler:Apply(character, source_position, hit_direction, hit_position, multiplier)
		set_ragdoll_state(ragdoll_runtime, character, true)
	end
	if type(duration) ~= "number" or duration <= 0 or humanoid.Health <= 0 then
		return applied
	end
	task.delay(duration, function()
		if recovery_tokens[character] ~= recovery_token or not character.Parent or humanoid.Health <= 0 then
			return
		end
		local removed = ragdoll_handler:Remove(character)
		local player = ragdoll_runtime.Players:GetPlayerFromCharacter(character)
		if removed and player then
		ragdoll_runtime.player_movement_service.RecoverPlayer(player)
		end
		set_ragdoll_state(ragdoll_runtime, character, false)
	end)
	return applied
end

function RagdollService.IsRagdolled(character)
	return ragdoll_handler and ragdoll_handler:IsRagdolled(character) or false
end

local function bind_character(ragdoll_runtime, character)
	local player = ragdoll_runtime.Players:GetPlayerFromCharacter(character)
	if player then
		set_player_ragdoll_state(player, false)
	end
	recovery_tokens[character] = nil
	local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 5)
	if not humanoid or bound_humanoids[humanoid] then
		return
	end
	bound_humanoids[humanoid] = true
	humanoid.BreakJointsOnDeath = false
	humanoid.RequiresNeck = false
	humanoid.Died:Connect(function()
		local source_position, hit_direction, hit_position = get_hit_data(ragdoll_runtime, character)
		RagdollService.Apply(ragdoll_runtime, character, source_position, hit_direction, hit_position, nil, 1)
	end)
end

local function bind_player(ragdoll_runtime, player)
	if player.Character then
		bind_character(ragdoll_runtime, player.Character)
	end
	player.CharacterAdded:Connect(function(character)
		bind_character(ragdoll_runtime, character)
	end)
end

function RagdollService.Setup(ragdoll_runtime)
	local modules = ragdoll_runtime.ServerStorage:WaitForChild("Modules", 5)
	local packages = modules and modules:WaitForChild("Packages", 5)
	local ragdoll_module = packages and packages:WaitForChild("RagdollHandler", 5)
	if not ragdoll_module then
		return
	end
	ragdoll_handler = require(ragdoll_module)
	ragdoll_state_remote = ragdoll_runtime.remote_map.RagdollState
	for _, player in ragdoll_runtime.Players:GetPlayers() do
		bind_player(ragdoll_runtime, player)
	end
	ragdoll_runtime.Players.PlayerAdded:Connect(function(player)
		bind_player(ragdoll_runtime, player)
	end)
end

return RagdollService
