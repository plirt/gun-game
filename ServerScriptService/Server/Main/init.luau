local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Framework = ReplicatedStorage.Modules.Shared.Framework
local Ballistics = require(ReplicatedStorage.Modules.Shared.Ballistics)
local NetworkProtocol = require(Framework.NetworkProtocol)
local WeaponConfig = require(ReplicatedStorage.Modules.Shared.WeaponConfig)

local CombatActorRegistry = require(script.Combat.CombatActorRegistry)
local CombatReplicationService = require(script.Combat.CombatReplicationService)
local HitscanDriver = require(script.Combat.Drivers.HitscanDriver)
local CombatAuthority = require(script.CombatAuthority)
local CombatDamageService = require(script.Combat.CombatDamageService)
local CombatEventStream = require(script.Combat.CombatEventStream)
local GrenadeDamageResolver = require(script.Combat.GrenadeDamageResolver)
local CombatPipeline = require(script.Combat.CombatPipeline)
local EconomyService = require(script.EconomyService)
local GrenadeEffects = require(script.GrenadeEffects)
local GrenadeService = require(script.GrenadeService)
local LagCompensationService = require(script.LagCompensationService)
local MatchService = require(script.MatchService)
local MissionService = require(script.MissionService)
local NpcFillService = require(script.NpcFillService)
local NpcAgentService = require(script.Npc.NpcAgentService)
local NpcRagdollService = require(script.Npc.NpcRagdollService)
local NpcRegistry = require(script.Npc.NpcRegistry)
local NpcThreatService = require(script.Npc.NpcThreatService)
local PlayerCharacterWeaponService = require(script.PlayerCharacterWeaponService)
local PlayerMovementService = require(script.PlayerMovementService)
local PlayerState = require(script.PlayerState)
local PseudoSpawnService = require(script.PseudoSpawnService)
local RagdollService = require(script.RagdollService)
local ReplayService = require(script.ReplayService)
local ShopService = require(script.ShopService)
local WeaponDriverRegistry = require(script.Combat.WeaponDriverRegistry)
local WeaponDamageResolver = require(script.WeaponDamageResolver)
local WeaponHitScanService = require(script.WeaponHitScanService)
local WeaponService = require(script.WeaponService)

local Main = {}

type DamagePolicy = WeaponDamageResolver.DamagePolicy

local function create_damage_policy(combat_authority, npc_hit_data, event_stream): DamagePolicy
	return {
		npc_hit_data = npc_hit_data,
		GetCombatEntity = function(humanoid)
			return combat_authority:GetCombatEntity(humanoid)
		end,
		CanDamage = function(attacker, victim)
			return combat_authority:CanDamage(attacker, victim)
		end,
		RecordDamage = function(attacker, humanoid)
			combat_authority:RecordDamage(attacker, humanoid)
		end,
		RecordDeath = function(humanoid)
			combat_authority:RecordDeath(humanoid)
		end,
		RecordLethalShot = function(attacker, humanoid, damage_application, item_id)
			event_stream:Emit("lethal_hit", {
				actor = attacker,
				humanoid = humanoid,
				item_id = item_id,
				origin = damage_application.origin,
				position = damage_application.position,
				direction = damage_application.direction,
				damage = damage_application.damage,
			})
		end,
		RecordApplication = function(attacker, damage_application, item_id, health_before, health_after)
			event_stream:Emit("damage_applied", {
				actor = attacker,
				humanoid = damage_application.humanoid,
				item_id = item_id,
				origin = damage_application.origin,
				position = damage_application.position,
				direction = damage_application.direction,
				damage = damage_application.damage,
				health_before = health_before,
				health_after = health_after,
			})
		end,
	}
end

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

	PlayerCharacterWeaponService.Setup(
		Players,
		ReplicatedStorage:WaitForChild("Guns"),
		remote_map.WeaponEquip
	)
	PseudoSpawnService.Setup()

	PlayerMovementService.Setup(Players, remote_map.MovementCommand, remote_map.MovementSnapshot)
	LagCompensationService.Setup(Players)

	local combat_authority = CombatAuthority.New()
	local combat_event_stream = CombatEventStream.New(1024)
	local combat_actor_registry = CombatActorRegistry.New(
		Players,
		PlayerCharacterWeaponService.GetEquippedGun,
		PlayerState.GetAttachments
	)
	local weapon_driver_registry = WeaponDriverRegistry.New()
	local combat_pipeline = CombatPipeline.New(combat_actor_registry, weapon_driver_registry, combat_event_stream)
	local damage_policy = create_damage_policy(combat_authority, npc_hit_data, combat_event_stream)

	local ragdoll_module = ServerStorage:WaitForChild("Modules"):WaitForChild("Packages"):WaitForChild("RagdollHandler")
	local RagdollHandler = require(ragdoll_module)
	local ragdoll_service = RagdollService.New(
		Players,
		RagdollHandler,
		remote_map.RagdollState,
		function(character)
			local hit_data = npc_hit_data[character]
			if not hit_data then
				return nil, nil, nil
			end
			return hit_data.origin, hit_data.direction, hit_data.position
		end,
		function(player, reason)
			combat_pipeline:CancelActor(player, reason)
		end,
		function(player)
			PlayerMovementService.RecoverPlayer(player)
		end
	)
	ragdoll_service:Start()

	local hit_scan_dependencies = {
		Players = Players,
		ballistics = Ballistics,
	}
	weapon_driver_registry:Replace("Hitscan", HitscanDriver.New({
		event_stream = combat_event_stream,
		damage_policy = damage_policy,
		hit_scan_dependencies = hit_scan_dependencies,
		hit_scan_service = WeaponHitScanService,
		damage_resolver = WeaponDamageResolver,
	}))
	CombatReplicationService.New(combat_event_stream, {
		Players = Players,
		weapon_replicate_remote = remote_map.WeaponReplicate,
	})
	WeaponService.Setup(Players, {
		WeaponFire = remote_map.WeaponFire,
		WeaponReload = remote_map.WeaponReload,
		WeaponHitConfirm = remote_map.WeaponHitConfirm,
		WeaponState = remote_map.WeaponState,
	}, combat_pipeline)

	NpcRegistry.Start()
	NpcThreatService.Setup(Players, remote_map.WeaponAim, remote_map.NpcCommand)
	NpcRagdollService.Setup(RagdollHandler, function(npc)
		return npc_hit_data[npc]
	end)
	NpcAgentService.Setup({
		can_damage = function(attacker, target)
			return combat_authority:CanDamage(attacker, target)
		end,
		get_objective_position = function()
			return combat_authority:GetObjectivePosition()
		end,
		for_each_actor = function(callback)
			combat_actor_registry:ForEach(callback)
		end,
		register_actor = function(entity, actor)
			return combat_actor_registry:Register(entity, actor)
		end,
		unregister_actor = function(entity)
			combat_actor_registry:Unregister(entity)
		end,
		cancel_actor = function(entity, reason)
			combat_pipeline:CancelActor(entity, reason)
		end,
	}, {
		guns = ReplicatedStorage:WaitForChild("Guns"),
		gun_configs = gun_configs,
		find_actor = function(entity)
			return combat_actor_registry:Find(entity)
		end,
		activate = function(entity, driver_id, action)
			return combat_pipeline:Activate(entity, driver_id, action)
		end,
	})
	NpcFillService.Setup(Players)

	MatchService.Setup(Players, combat_authority, economy, NpcFillService, remotes)

	ReplayService.Setup(
		Players,
		remote_map.ReplayCameraSnapshot,
		remote_map.DeathReplayData,
		combat_event_stream
	)

	local grenade_damage_resolver = GrenadeDamageResolver.New(
		combat_actor_registry,
		damage_policy,
		CombatDamageService,
		ragdoll_service
	)
	local grenade_effects = GrenadeEffects.New(Players, remote_map.GrenadeExplode)
	GrenadeService.Setup(Players, {
		GrenadeEquip = remote_map.GrenadeEquip,
		GrenadeThrow = remote_map.GrenadeThrow,
		GrenadeThrowResult = remote_map.GrenadeThrowResult,
	}, combat_pipeline, weapon_driver_registry, combat_event_stream, grenade_damage_resolver, grenade_effects)

	MissionService.Setup(
		remote_map.MissionStart,
		remote_map.MissionUpdate,
		PlayerMovementService.ResyncPlayer
	)
end

return Main
