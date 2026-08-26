local ServerScriptService = game:GetService("ServerScriptService")

local Main = ServerScriptService.Server.Main
local CombatDamageService = require(Main.Combat.CombatDamageService)
local GrenadeDamageResolver = require(Main.Combat.GrenadeDamageResolver)

local function create_actor(name, position)
	local model = Instance.new("Model")
	model.Name = name
	local humanoid = Instance.new("Humanoid")
	humanoid.Parent = model
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Anchored = true
	root.CanCollide = false
	root.Position = position
	root.Parent = model
	model.Parent = workspace
	local actor = {}
	function actor:GetEntity()
		return model
	end
	function actor:GetCharacter()
		return model
	end
	function actor:GetHumanoid()
		return humanoid
	end
	function actor:GetRootPart()
		return root
	end
	function actor:IsAlive()
		return humanoid.Health > 0
	end
	return actor, model, humanoid
end

return function(context)
	context.Test("grenade damage resolves every target through the combat actor registry", function()
		local attacker_actor, attacker, attacker_humanoid = create_actor("GrenadeAttacker", Vector3.new(0, 100, 0))
		local target_actor, target, target_humanoid = create_actor("GrenadeTarget", Vector3.new(8, 100, 0))
		local actors = { attacker_actor, target_actor }
		local registry = {}
		function registry:Find(entity)
			for _, actor in actors do
				if actor:GetEntity() == entity then
					return actor
				end
			end
			return nil
		end
		function registry:ForEach(callback)
			for _, actor in actors do
				callback(actor)
			end
		end

		local recorded_damage = 0
		local emitted = 0
		local npc_hit_data = setmetatable({}, { __mode = "k" })
		local damage_policy = {
			npc_hit_data = npc_hit_data,
			GetCombatEntity = function()
				return nil
			end,
			CanDamage = function()
				return true
			end,
			RecordDamage = function()
				recorded_damage += 1
			end,
			RecordDeath = function() end,
			RecordLethalShot = function() end,
			RecordApplication = function()
				emitted += 1
			end,
		}
		local ragdoll_applications = 0
		local ragdoll = {
			Apply = function()
				ragdoll_applications += 1
				return true
			end,
		}
		local resolver = GrenadeDamageResolver.New(registry, damage_policy, CombatDamageService, ragdoll)
		local grenade = Instance.new("Model")
		grenade.Parent = workspace
		local applied = resolver:Apply(attacker, grenade, Vector3.new(0, 100, 0))

		context.expect.Equal(applied, 2)
		context.expect.Equal(recorded_damage, 2)
		context.expect.Equal(ragdoll_applications, 2)
		context.expect.Equal(emitted, 2)
		context.expect.Truthy(attacker_humanoid.Health < 100)
		context.expect.Truthy(target_humanoid.Health < 100)
		context.expect.Truthy(npc_hit_data[target] ~= nil)

		grenade:Destroy()
		attacker:Destroy()
		target:Destroy()
	end)
end
