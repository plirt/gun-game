local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Framework = ReplicatedStorage.Modules.Shared.Framework
local Ballistics = require(ReplicatedStorage.Modules.Shared.Ballistics)
local NetworkProtocol = require(Framework.NetworkProtocol)
local WeaponConfig = require(ReplicatedStorage.Modules.Shared.WeaponConfig)
local WeaponMath = require(ReplicatedStorage.Modules.Shared.WeaponMath)

local CombatActorRegistry = require(script.Combat.CombatActorRegistry)
local CombatAuthority = require(script.CombatAuthority)
local CombatDamageService = require(script.Combat.CombatDamageService)
local CombatEventStream = require(script.Combat.CombatEventStream)
local CombatPipeline = require(script.Combat.CombatPipeline)
local EconomyService = require(script.EconomyService)
local GrenadeService = require(script.GrenadeService)
local LagCompensationService = require(script.LagCompensationService)
local MatchService = require(script.MatchService)
local MissionService = require(script.MissionService)
local NpcFillService = require(script.NpcFillService)
local PlayerCharacterWeaponService = require(script.PlayerCharacterWeaponService)
local PlayerMovementService = require(script.PlayerMovementService)
local PlayerState = require(script.PlayerState)
local PseudoSpawnService = require(script.PseudoSpawnService)
local RagdollService = require(script.RagdollService)
local ReplayService = require(script.ReplayService)
local ShopService = require(script.ShopService)
local WeaponDriverRegistry = require(script.Combat.WeaponDriverRegistry)
local WeaponService = require(script.WeaponService)

local Main = {}

function Main.Start()
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local remote_map = NetworkProtocol.EnsureServer(remotes)
	local gun_configs = ReplicatedStorage:WaitForChild("GunConfigs")
	local npc_hit_data = setmetatable({}, { __mode = "k" })

	PlayerState.Start(Players, gun_configs, WeaponConfig.Normalize)
	local economy = EconomyService.New({
		GetBalance = PlayerState.GetBalance,
		ApplyCashDelta = PlayerState.ApplyCashDelta,
	}, function(player, reason, amount, balance)
		remote_map.ShopUpdated:FireClient(player, reason, amount, balance)
	end)
	ShopService.Start(remote_map.ShopRequest, remote_map.ShopUpdated, economy)

	local character_weapon_capabilities = {
		Players = Players,
		ReplicatedStorage = ReplicatedStorage,
		remotes = remotes,
	}
	PlayerCharacterWeaponService.Setup(character_weapon_capabilities)
	PseudoSpawnService.Setup()

	local movement_capabilities = {
		Players = Players,
		remote_map = remote_map,
	}
	PlayerMovementService.Setup(movement_capabilities)
	LagCompensationService.Setup({ Players = Players })

	local combat_authority = CombatAuthority.New()
	local combat_event_stream = CombatEventStream.New(1024)
	local combat_actor_registry = CombatActorRegistry.New(
		Players,
		PlayerCharacterWeaponService.GetEquippedGun,
		PlayerState.GetAttachments
	)
	local weapon_driver_registry = WeaponDriverRegistry.New()
	local combat_pipeline = CombatPipeline.New(combat_actor_registry, weapon_driver_registry, combat_event_stream)

	local ragdoll_capabilities = {
		Players = Players,
		ServerStorage = ServerStorage,
		remote_map = remote_map,
		npc_hit_data = npc_hit_data,
		combat_pipeline = combat_pipeline,
		player_movement_service = PlayerMovementService,
	}
	RagdollService.Setup(ragdoll_capabilities)

	local weapon_capabilities = {
		Players = Players,
		ballistics = Ballistics,
		combat_authority = combat_authority,
		combat_event_stream = combat_event_stream,
		combat_pipeline = combat_pipeline,
		npc_hit_data = npc_hit_data,
		remote_map = remote_map,
		remotes = remotes,
		weapon_driver_registry = weapon_driver_registry,
	}
	WeaponService.Setup(weapon_capabilities)

	local npc_capabilities = {
		Players = Players,
		ReplicatedStorage = ReplicatedStorage,
		ServerStorage = ServerStorage,
		combat_actor_registry = combat_actor_registry,
		combat_authority = combat_authority,
		combat_pipeline = combat_pipeline,
		gun_configs = gun_configs,
		npc_hit_data = npc_hit_data,
		remote_map = remote_map,
		remotes = remotes,
		weapon_math = WeaponMath,
	}
	NpcFillService.Setup(npc_capabilities)

	local match_capabilities = {
		Players = Players,
		combat_authority = combat_authority,
		economy = economy,
		npc_fill_service = NpcFillService,
		remotes = remotes,
	}
	MatchService.Setup(match_capabilities)

	ReplayService.Setup({
		Players = Players,
		combat_event_stream = combat_event_stream,
		remote_map = remote_map,
	})

	GrenadeService.Setup({
		Players = Players,
		combat_authority = combat_authority,
		combat_damage_service = CombatDamageService,
		combat_event_stream = combat_event_stream,
		combat_pipeline = combat_pipeline,
		npc_hit_data = npc_hit_data,
		ragdoll_capabilities = ragdoll_capabilities,
		ragdoll_service = RagdollService,
		remote_map = remote_map,
		weapon_driver_registry = weapon_driver_registry,
	})

	MissionService.Setup({
		player_movement_service = PlayerMovementService,
		remotes = remotes,
	})
end

return Main
