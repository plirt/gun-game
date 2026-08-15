local NpcRagdollService = {}

local NpcAgentService = require(script.Parent.NpcAgentService)
local NpcRegistry = require(script.Parent.NpcRegistry)
local NpcThreatService = require(script.Parent.NpcThreatService)

local RAGDOLL_HEALTH = 10
local RAGDOLL_SETTLE_SECONDS = 0.8

local bound_npcs = setmetatable({}, { __mode = "k" })

local function freeze_ragdoll(npc)
	if not npc.Parent then
		return
	end
	for _, descendant in npc:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.AssemblyLinearVelocity = Vector3.zero
			descendant.AssemblyAngularVelocity = Vector3.zero
			descendant.Anchored = true
		end
	end
end

local function bind_npc(ragdoll_runtime, npc, RagdollHandler)
	if not npc:IsA("Model") or bound_npcs[npc] then
		return
	end

	local humanoid = npc:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end

	bound_npcs[npc] = true
	humanoid.BreakJointsOnDeath = false
	humanoid.RequiresNeck = false

	local dropped_gun = false
	local freeze_scheduled = false
	local function apply()
		if not npc.Parent then
			return
		end
		local hit_data = ragdoll_runtime.npc_hit_data[npc]
		NpcThreatService.SetState(npc, "ragdolled")
		if not dropped_gun then
			dropped_gun = true
			NpcAgentService.DropGun(npc, hit_data and hit_data.direction)
		end
		if not RagdollHandler:IsRagdolled(npc) then
			RagdollHandler:Apply(
				npc,
				hit_data and hit_data.origin,
				hit_data and hit_data.direction,
				hit_data and hit_data.position
			)
		end
		if not freeze_scheduled then
			freeze_scheduled = true
			task.delay(RAGDOLL_SETTLE_SECONDS, freeze_ragdoll, npc)
		end
	end

	if humanoid.Health <= RAGDOLL_HEALTH then
		apply()
		return
	end

	local health_connection
	local died_connection
	health_connection = humanoid.HealthChanged:Connect(function(health)
		if health <= RAGDOLL_HEALTH then
			apply()
			if health_connection then
				health_connection:Disconnect()
			end
			if died_connection then
				died_connection:Disconnect()
			end
		end
	end)
	died_connection = humanoid.Died:Connect(function()
		apply()
		if health_connection then
			health_connection:Disconnect()
		end
		if died_connection then
			died_connection:Disconnect()
		end
	end)
end

function NpcRagdollService.Setup(ragdoll_runtime)
	local packages = ragdoll_runtime.ServerStorage:FindFirstChild("Modules") and ragdoll_runtime.ServerStorage.Modules:FindFirstChild("Packages")
	local ragdoll_module = packages and packages:FindFirstChild("RagdollHandler")
	if not ragdoll_module then
		return
	end

	local RagdollHandler = require(ragdoll_module)
	NpcRegistry.ObserveAdded(function(npc)
		bind_npc(ragdoll_runtime, npc, RagdollHandler)
	end)
end
return NpcRagdollService
