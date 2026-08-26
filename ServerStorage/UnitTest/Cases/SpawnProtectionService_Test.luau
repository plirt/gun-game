local Main = game:GetService("ServerScriptService").Server.Main

local CombatDamageService = require(Main.Combat.CombatDamageService)
local GrenadeDamageResolver = require(Main.Combat.GrenadeDamageResolver)
local SpawnProtectionService = require(Main.SpawnProtectionService)
local ServerConstants = require(Main.ServerConstants)

local function create_character(name: string, position: Vector3)
	local character = Instance.new("Model")
	character.Name = name
	local humanoid = Instance.new("Humanoid")
	humanoid.Parent = character
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Anchored = true
	root.Position = position
	root.Parent = character
	character.Parent = workspace
	return character, humanoid, root
end

return function(test_context)
	local expect = test_context.expect

	-- Mission protection is intentionally brief so combat cannot be delayed indefinitely.
	test_context.Test("mission spawn protection lasts ten seconds", function()
		expect.Equal(ServerConstants.SPAWN_PROTECTION_SECONDS, 10)
	end)

	-- Accepted attacks can consume the named spawn protection immediately.
	test_context.Test("spawn protection can be consumed on attack", function()
		local character = Instance.new("Model")
		local force_field = SpawnProtectionService.Apply(character, 60)
		local player = { Character = character }
		expect.Truthy(SpawnProtectionService.RemoveForPlayer(player))
		expect.Equal(force_field.Parent, nil)
		expect.Falsy(SpawnProtectionService.IsProtected(character))
		expect.Falsy(SpawnProtectionService.RemoveForPlayer(player))
		character:Destroy()
	end)

	-- Applying protection creates one visible ForceField and refreshes existing protection.
	test_context.Test("spawn protection creates and refreshes one force field", function()
		local character = Instance.new("Model")
		local first = SpawnProtectionService.Apply(character, 60)
		expect.Truthy(first.Visible)
		expect.Truthy(SpawnProtectionService.IsProtected(character))
		local second = SpawnProtectionService.Apply(character, 60)
		expect.Falsy(first == second)
		expect.Equal(first.Parent, nil)
		expect.Equal(character:FindFirstChildWhichIsA("ForceField"), second)
		character:Destroy()
	end)

	-- Invalid durations fail before a misleading permanent protection field can be created.
	test_context.Test("spawn protection rejects invalid durations", function()
		local character = Instance.new("Model")
		expect.Throws(function()
			SpawnProtectionService.Apply(character, 0)
		end)
		expect.Falsy(SpawnProtectionService.IsProtected(character))
		character:Destroy()
	end)

	-- Protected humanoids do not mutate damage bookkeeping or health.
	test_context.Test("combat damage skips protected characters", function()
		local character, humanoid = create_character("ProtectedDamageTarget", Vector3.new(0, 100, 0))
		SpawnProtectionService.Apply(character, 60)
		local recorded_damage = 0
		local recorded_applications = 0
		CombatDamageService.Apply({
			npc_hit_data = setmetatable({}, { __mode = "k" }),
			RecordDamage = function()
				recorded_damage += 1
			end,
			RecordDeath = function() end,
			RecordLethalShot = function() end,
			RecordApplication = function()
				recorded_applications += 1
			end,
		}, Instance.new("Model"), {
			{
				humanoid = humanoid,
				damage = 100,
				hit_model = character,
				origin = Vector3.zero,
				position = Vector3.zero,
				direction = Vector3.zAxis,
			},
		}, "TEST")
		expect.Equal(humanoid.Health, 100)
		expect.Equal(recorded_damage, 0)
		expect.Equal(recorded_applications, 0)
		character:Destroy()
	end)

	-- Grenades exclude protected targets before ragdoll and damage application.
	test_context.Test("grenades skip protected targets before knockback", function()
		local character, humanoid, root = create_character("ProtectedGrenadeTarget", Vector3.new(0, 100, 0))
		SpawnProtectionService.Apply(character, 60)
		local actor = {
			GetEntity = function()
				return character
			end,
			GetCharacter = function()
				return character
			end,
			GetHumanoid = function()
				return humanoid
			end,
			GetRootPart = function()
				return root
			end,
			IsAlive = function()
				return true
			end,
		}
		local registry = {
			Find = function()
				return nil
			end,
			ForEach = function(_, callback)
				callback(actor)
			end,
		}
		local ragdoll_applications = 0
		local damage_policy = {
			npc_hit_data = setmetatable({}, { __mode = "k" }),
			GetCombatEntity = function() return nil end,
			CanDamage = function() return true end,
			RecordDamage = function() end,
			RecordDeath = function() end,
			RecordLethalShot = function() end,
		}
		local ragdoll_service = {
			Apply = function()
				ragdoll_applications += 1
			end,
		}
		local resolver = GrenadeDamageResolver.New(registry, damage_policy, CombatDamageService, ragdoll_service)
		local grenade = Instance.new("Model")
		grenade.Parent = workspace
		local applied = resolver:Apply(Instance.new("Model"), grenade, Vector3.new(0, 100, 0))
		expect.Equal(applied, 0)
		expect.Equal(ragdoll_applications, 0)
		expect.Equal(humanoid.Health, 100)
		grenade:Destroy()
		character:Destroy()
	end)
end
