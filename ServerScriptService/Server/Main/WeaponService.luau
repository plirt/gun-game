local WeaponService = {}

local WeaponDamageResolver = require(script.Parent.WeaponDamageResolver)
local WeaponFireValidator = require(script.Parent.WeaponFireValidator)
local WeaponHitScanService = require(script.Parent.WeaponHitScanService)
local WeaponReloadService = require(script.Parent.WeaponReloadService)
local WeaponRuntimeStore = require(script.Parent.WeaponRuntimeStore)
local CombatReplicationService = require(script.Parent.Combat.CombatReplicationService)
local HitscanDriver = require(script.Parent.Combat.Drivers.HitscanDriver)
local ServerConstants = require(script.Parent.ServerConstants)
local RemoteRateLimiter = require(script.Parent.RemoteRateLimiter)

local fire_remote_limiter = RemoteRateLimiter.New(
	ServerConstants.WEAPON_FIRE_REMOTE_RATE,
	ServerConstants.WEAPON_FIRE_REMOTE_BURST
)
local reload_remote_limiter = RemoteRateLimiter.New(
	ServerConstants.WEAPON_RELOAD_REMOTE_RATE,
	ServerConstants.WEAPON_RELOAD_REMOTE_BURST
)
local sync_sequences = setmetatable({}, { __mode = "k" })
local weapon_state_delivery = setmetatable({}, { __mode = "k" })
local pending_hit_counts = setmetatable({}, { __mode = "k" })
local hit_confirm_scheduled = setmetatable({}, { __mode = "k" })
local WEAPON_STATE_SEND_INTERVAL = 0.1
local HIT_CONFIRM_SEND_INTERVAL = 0.03
local hit_scan_dependencies = nil
local combat_replication = nil

local function next_sync_sequence(player, gun_name)
	local sequences = sync_sequences[player]
	if not sequences then
		sequences = {}
		sync_sequences[player] = sequences
	end
	sequences[gun_name] = (sequences[gun_name] or 0) + 1
	return sequences[gun_name]
end

local function get_weapon_state_delivery(player)
	local delivery = weapon_state_delivery[player]
	if delivery then
		return delivery
	end
	delivery = {
		last_sent = {},
		pending = {},
		scheduled = {},
	}
	weapon_state_delivery[player] = delivery
	return delivery
end

local function send_weapon_state(weapon_runtime, player, gun_name, accepted, code)
	local snapshot = WeaponRuntimeStore.GetSnapshot(player, gun_name)
	if not snapshot then
		return
	end
	local delivery = get_weapon_state_delivery(player)
	delivery.pending[gun_name] = nil
	snapshot.sequence = next_sync_sequence(player, snapshot.gun_name)
	snapshot.accepted = accepted
	snapshot.code = code
	delivery.last_sent[gun_name] = os.clock()
	weapon_runtime.weapon_state_remote:FireClient(player, snapshot)
end

local function queue_weapon_state(weapon_runtime, player, gun_name, accepted, code)
	if type(gun_name) ~= "string" or gun_name == "" then
		return
	end
	local delivery = get_weapon_state_delivery(player)
	delivery.pending[gun_name] = {
		accepted = accepted,
		code = code,
	}
	if delivery.scheduled[gun_name] then
		return
	end
	delivery.scheduled[gun_name] = true
	local elapsed = os.clock() - (delivery.last_sent[gun_name] or 0)
	local delay_time = math.max(WEAPON_STATE_SEND_INTERVAL - elapsed, 0)
	task.delay(delay_time, function()
		if not player.Parent then
			return
		end
		local latest_delivery = weapon_state_delivery[player]
		local pending = latest_delivery and latest_delivery.pending[gun_name]
		if latest_delivery then
			latest_delivery.scheduled[gun_name] = nil
		end
		if pending then
			send_weapon_state(weapon_runtime, player, gun_name, pending.accepted, pending.code)
		end
	end)
end

local function report_confirmed_hits(weapon_runtime, player, applications)
	if #applications == 0 then
		return
	end
	pending_hit_counts[player] = (pending_hit_counts[player] or 0) + #applications
	if hit_confirm_scheduled[player] then
		return
	end
	hit_confirm_scheduled[player] = true
	task.delay(HIT_CONFIRM_SEND_INTERVAL, function()
		hit_confirm_scheduled[player] = nil
		local hit_count = pending_hit_counts[player] or 0
		pending_hit_counts[player] = nil
		if hit_count > 0 and player.Parent then
			weapon_runtime.weapon_hit_confirm_remote:FireClient(player, hit_count)
		end
	end)
end

local function on_fire(weapon_runtime, player, gun_name, origin, base_direction, fire_time)
	local validation = WeaponFireValidator.Validate(player, gun_name, origin, base_direction, fire_time)
	if not validation.ok then
		queue_weapon_state(weapon_runtime, player, gun_name, false, validation.code)
		return
	end
	WeaponRuntimeStore.ConsumeFire(validation.weapon_state, os.clock(), validation.spread_heat)
	queue_weapon_state(weapon_runtime, player, validation.gun_name, true, nil)
	local result = weapon_runtime.combat_pipeline:Activate(player, "Hitscan", {
		item_id = validation.gun_name,
		origin = validation.origin,
		directions = validation.directions,
		config = validation.config,
		fire_time = validation.fire_time,
		play_sound = true,
		on_applications = function(applications)
			report_confirmed_hits(weapon_runtime, player, applications)
		end,
	})
	if not result.ok then
		queue_weapon_state(weapon_runtime, player, validation.gun_name, false, result.code)
	end
end

function WeaponService.Setup(weapon_runtime)
	weapon_runtime.weapon_replicate_remote = weapon_runtime.remote_map.WeaponReplicate
	weapon_runtime.weapon_hit_confirm_remote = weapon_runtime.remote_map.WeaponHitConfirm
	weapon_runtime.weapon_state_remote = weapon_runtime.remote_map.WeaponState
	hit_scan_dependencies = {
		Players = weapon_runtime.Players,
		ballistics = weapon_runtime.ballistics,
	}
	local event_stream = weapon_runtime.combat_event_stream
	weapon_runtime.weapon_driver_registry:Replace("Hitscan", HitscanDriver.New({
		event_stream = event_stream,
		combat_authority = weapon_runtime.combat_authority,
		npc_hit_data = weapon_runtime.npc_hit_data,
		hit_scan_dependencies = hit_scan_dependencies,
		hit_scan_service = WeaponHitScanService,
		damage_resolver = WeaponDamageResolver,
	}))
	combat_replication = CombatReplicationService.New(event_stream, {
		Players = weapon_runtime.Players,
		weapon_replicate_remote = weapon_runtime.weapon_replicate_remote,
	})
	weapon_runtime.remotes.WeaponReload.OnServerEvent:Connect(function(player, gun_name)
		if not RemoteRateLimiter.Allow(reload_remote_limiter, player) then
			return
		end
		local result = WeaponReloadService.Reload(player, gun_name, function()
			send_weapon_state(weapon_runtime, player, gun_name, true, nil)
		end)
		if not result.ok then
			queue_weapon_state(weapon_runtime, player, gun_name, false, result.code)
		end
	end)
	weapon_runtime.remotes.WeaponFire.OnServerEvent:Connect(function(player, gun_name, origin, base_direction, fire_time)
		if not RemoteRateLimiter.Allow(fire_remote_limiter, player) then
			return
		end
		on_fire(weapon_runtime, player, gun_name, origin, base_direction, fire_time)
	end)
	weapon_runtime.Players.PlayerRemoving:Connect(function(player)
		sync_sequences[player] = nil
		weapon_state_delivery[player] = nil
		pending_hit_counts[player] = nil
		hit_confirm_scheduled[player] = nil
		RemoteRateLimiter.Clear(fire_remote_limiter, player)
		RemoteRateLimiter.Clear(reload_remote_limiter, player)
	end)
end

return WeaponService
