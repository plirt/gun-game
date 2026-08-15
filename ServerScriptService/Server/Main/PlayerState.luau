local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LoadoutSlots = require(ReplicatedStorage.Modules.Shared.LoadoutSlots)
local CombatTypes = require(script.Parent.CombatTypes)
local PlayerDataSchema = require(script.Parent.PlayerDataSchema)
local PlayerDataStore = require(script.Parent.PlayerDataStore)
local PlayerSaveQueue = require(script.Parent.PlayerSaveQueue)

local PlayerState = {}

export type WeaponRuntimeState = CombatTypes.WeaponRuntimeState
export type ProfileSnapshot = {
	cash: number,
	inventory: { [string]: boolean },
	loadout: { [number]: string },
	backpack: { [string]: { x: number, y: number } },
	attachments: { [string]: { [string]: string } },
}

export type CashMutationFailure = "invalid_amount" | "profile_read_only"
export type CashMutationResult =
	{ success: true, previous_balance: number, current_balance: number }
	| { success: false, reason: CashMutationFailure }

type Profile = CombatTypes.PlayerState
type WeaponConfig = CombatTypes.WeaponConfig
type NormalizeConfig = (config: unknown) -> WeaponConfig

local SAVE_FLUSH_INTERVAL = 20
local SESSION_HEARTBEAT_INTERVAL = 40
local SESSION_HEARTBEAT_RETRY_INTERVAL = 10

local states: { [Player]: Profile } = {}
local dirty_players: { [Player]: boolean } = {}
local save_session_ids: { [Player]: string } = {}
local read_only_players: { [Player]: boolean } = {}
local loading_players: { [Player]: BindableEvent } = {}
local heartbeat_due_at: { [Player]: number } = {}
local heartbeat_in_flight: { [Player]: boolean } = {}
local closing_players: { [Player]: BindableEvent } = {}
local config_cache: { [string]: WeaponConfig } = {}
local gun_configs: Folder
local normalize_config: NormalizeConfig

local function create_default_state(): Profile
	return {
		cash = 1000,
		inventory = { GLOCK = true, GRENADE = true },
		loadout = { [1] = "GLOCK", [2] = "", [3] = "GRENADE" },
		backpack = { GLOCK = { x = 1, y = 1 } },
		attachments = {},
		weapon_states = {},
	}
end

local function clone_string_map(map): { [string]: boolean }
	local result = {}
	if type(map) ~= "table" then
		return result
	end
	for key, value in map do
		if type(key) == "string" and value == true then
			result[key] = true
		end
	end
	return result
end

local function clone_backpack(map): { [string]: { x: number, y: number } }
	local result = {}
	if type(map) ~= "table" then
		return result
	end
	for gun_id, placement in map do
		if type(gun_id) == "string" and type(placement) == "table" then
			local x = tonumber(placement.x)
			local y = tonumber(placement.y)
			if x and y then
				result[gun_id] = { x = math.floor(x), y = math.floor(y) }
			end
		end
	end
	return result
end

local function clone_attachments(map): { [string]: { [string]: string } }
	local result = {}
	if type(map) ~= "table" then
		return result
	end
	for gun_id, attachments in map do
		if type(gun_id) == "string" and type(attachments) == "table" then
			local gun_attachments = {}
			for attachment_type, attachment_name in attachments do
				if type(attachment_type) == "string" and type(attachment_name) == "string" and attachment_name ~= "" then
					gun_attachments[attachment_type] = attachment_name
				end
			end
			if next(gun_attachments) then
				result[gun_id] = gun_attachments
			end
		end
	end
	return result
end

local function apply_saved_data(default_state: Profile, data): Profile
	if type(data) ~= "table" then
		return default_state
	end
	local cash = tonumber(data.cash)
	if cash then
		default_state.cash = math.max(0, math.floor(cash))
	end
	local inventory = clone_string_map(data.inventory)
	if next(inventory) then
		default_state.inventory = inventory
		default_state.inventory.GLOCK = true
	end
	default_state.inventory.GRENADE = true
	if type(data.loadout) == "table" then
		for _, slot in LoadoutSlots.GetAll() do
			if type(data.loadout[slot.id]) == "string" then
				default_state.loadout[slot.id] = data.loadout[slot.id]
			end
		end
	end
	if default_state.loadout[3] == "" then
		default_state.loadout[3] = "GRENADE"
	end
	local backpack = clone_backpack(data.backpack)
	if next(backpack) then
		default_state.backpack = backpack
	end
	default_state.attachments = clone_attachments(data.attachments)
	return default_state
end

local function inventory_array_to_map(data)
	if type(data) ~= "table" or type(data.inventory) ~= "table" then
		return data
	end
	local inventory = {}
	for key, value in data.inventory do
		if type(key) == "number" and type(value) == "string" then
			inventory[value] = true
		elseif type(key) == "string" and value == true then
			inventory[key] = true
		end
	end
	data.inventory = inventory
	return data
end

local function sync_cash_leaderstat(player: Player, state: Profile)
	local leaderstats = player:FindFirstChild("leaderstats")
	if not leaderstats then
		leaderstats = Instance.new("Folder")
		leaderstats.Name = "leaderstats"
		leaderstats.Parent = player
	end
	local cash = leaderstats:FindFirstChild("Cash")
	if not cash then
		cash = Instance.new("IntValue")
		cash.Name = "Cash"
		cash.Parent = leaderstats
	end
	(cash :: IntValue).Value = state.cash
end

local function get_required_profile(player: Player): Profile
	local state = states[player]
	if state then
		return state
	end
	local active_load = loading_players[player]
	if active_load then
		active_load.Event:Wait()
		return assert(states[player], "player state load completed without a profile")
	end

	local load_complete = Instance.new("BindableEvent")
	loading_players[player] = load_complete
	local session_id = HttpService:GenerateGUID(false)
	save_session_ids[player] = session_id
	local opened, saved_data = PlayerDataStore.Open(player, session_id)
	local migrated_data = opened and PlayerDataSchema.Migrate(saved_data, player) or nil
	state = apply_saved_data(create_default_state(), migrated_data or inventory_array_to_map(saved_data))

	read_only_players[player] = not opened or nil
	if opened then
		heartbeat_due_at[player] = os.clock() + SESSION_HEARTBEAT_INTERVAL
	else
		player:SetAttribute("data_read_only", true)
	end
	states[player] = state
	sync_cash_leaderstat(player, state)
	loading_players[player] = nil
	load_complete:Fire()
	load_complete:Destroy()
	return state
end

local function mark_dirty(player: Player)
	if read_only_players[player] then
		return
	end
	dirty_players[player] = true
	PlayerSaveQueue.Enqueue(player)
end

local function lose_session(player: Player)
	read_only_players[player] = true
	heartbeat_due_at[player] = nil
	dirty_players[player] = nil
	PlayerSaveQueue.Clear(player)
	player:SetAttribute("data_read_only", true)
	task.defer(function()
		if player.Parent then
			player:Kick("Your data session is active on another server. Please rejoin.")
		end
	end)
end

local function save_player(player: Player): boolean
	local state = states[player]
	local session_id = save_session_ids[player]
	if not state or not session_id or read_only_players[player] then
		return false
	end
	local saved, code = PlayerDataStore.Save(player, session_id, PlayerDataSchema.Serialize(player, session_id, state))
	if saved then
		dirty_players[player] = nil
		PlayerSaveQueue.Clear(player)
		heartbeat_due_at[player] = os.clock() + SESSION_HEARTBEAT_INTERVAL
	elseif code == "lease_lost" then
		lose_session(player)
	end
	return saved
end

local function save_if_dirty(player: Player): boolean
	if read_only_players[player] or not dirty_players[player] then
		return true
	end
	return save_player(player)
end

local function renew_player_session(player: Player)
	local session_id = save_session_ids[player]
	if not session_id or read_only_players[player] or not states[player] or closing_players[player] then
		heartbeat_in_flight[player] = nil
		heartbeat_due_at[player] = nil
		return
	end
	local renewed, code = PlayerDataStore.Renew(player, session_id)
	heartbeat_in_flight[player] = nil
	if save_session_ids[player] ~= session_id or not states[player] or closing_players[player] then
		heartbeat_due_at[player] = nil
		return
	end
	if renewed then
		heartbeat_due_at[player] = os.clock() + SESSION_HEARTBEAT_INTERVAL
	elseif code == "lease_lost" then
		lose_session(player)
	else
		heartbeat_due_at[player] = os.clock() + SESSION_HEARTBEAT_RETRY_INTERVAL
	end
end

local function close_player_session(player: Player): boolean
	local active_close = closing_players[player]
	if active_close then
		active_close.Event:Wait()
		return states[player] == nil
	end
	local close_complete = Instance.new("BindableEvent")
	closing_players[player] = close_complete
	heartbeat_due_at[player] = nil

	local closed = read_only_players[player] == true
	local state = states[player]
	local session_id = save_session_ids[player]
	if state and session_id and not read_only_players[player] then
		local saved, code = PlayerDataStore.SaveAndRelease(
			player,
			session_id,
			PlayerDataSchema.Serialize(player, session_id, state)
		)
		closed = saved
		if code == "lease_lost" then
			lose_session(player)
		end
	end

	if closed then
		states[player] = nil
		dirty_players[player] = nil
		PlayerSaveQueue.Remove(player)
		save_session_ids[player] = nil
		read_only_players[player] = nil
	end
	closing_players[player] = nil
	close_complete:Fire()
	close_complete:Destroy()
	return closed
end

function PlayerState.GetSnapshot(player: Player): ProfileSnapshot
	local state = get_required_profile(player)
	return {
		cash = state.cash,
		inventory = table.clone(state.inventory),
		loadout = table.clone(state.loadout),
		backpack = clone_backpack(state.backpack),
		attachments = clone_attachments(state.attachments),
	}
end

function PlayerState.GetBalance(player: Player): number
	return get_required_profile(player).cash
end

function PlayerState.ApplyCashDelta(player: Player, amount: number): CashMutationResult
	if amount ~= amount or amount == math.huge or amount == -math.huge or amount % 1 ~= 0 then
		return { success = false, reason = "invalid_amount" }
	end
	local state = get_required_profile(player)
	if read_only_players[player] then
		return { success = false, reason = "profile_read_only" }
	end
	local previous_balance = state.cash
	state.cash = math.max(0, previous_balance + amount)
	mark_dirty(player)
	sync_cash_leaderstat(player, state)
	return {
		success = true,
		previous_balance = previous_balance,
		current_balance = state.cash,
	}
end

function PlayerState.HasItem(player: Player, item_id: string): boolean
	return get_required_profile(player).inventory[item_id] == true
end

function PlayerState.IsEquipped(player: Player, item_id: string): boolean
	local state = get_required_profile(player)
	for _, slot in LoadoutSlots.GetAll() do
		if state.loadout[slot.id] == item_id then
			return true
		end
	end
	return false
end

function PlayerState.IsInBackpack(player: Player, item_id: string): boolean
	return get_required_profile(player).backpack[item_id] ~= nil
end

function PlayerState.GetAttachments(player: Player, item_id: string): { [string]: string }
	return table.clone(get_required_profile(player).attachments[item_id] or {})
end

function PlayerState.GrantItem(player: Player, item_id: string)
	local state = get_required_profile(player)
	if not state.inventory[item_id] then
		state.inventory[item_id] = true
		mark_dirty(player)
	end
end

function PlayerState.UpdateLoadout(player: Player, assignments: { [number]: string })
	local state = get_required_profile(player)
	for slot, item_id in assignments do
		state.loadout[slot] = item_id
	end
	mark_dirty(player)
end

function PlayerState.PlaceBackpackItem(player: Player, item_id: string, x: number, y: number)
	get_required_profile(player).backpack[item_id] = { x = x, y = y }
	mark_dirty(player)
end

function PlayerState.RemoveBackpackItem(player: Player, item_id: string)
	local state = get_required_profile(player)
	state.backpack[item_id] = nil
	for _, slot in LoadoutSlots.GetAll() do
		if state.loadout[slot.id] == item_id then
			state.loadout[slot.id] = ""
		end
	end
	mark_dirty(player)
end

function PlayerState.SetAttachment(player: Player, item_id: string, attachment_type: string, attachment_name: string?)
	local state = get_required_profile(player)
	state.attachments[item_id] = state.attachments[item_id] or {}
	if attachment_name and attachment_name ~= "" then
		state.attachments[item_id][attachment_type] = attachment_name
	else
		state.attachments[item_id][attachment_type] = nil
		if not next(state.attachments[item_id]) then
			state.attachments[item_id] = nil
		end
	end
	mark_dirty(player)
end

function PlayerState.GetConfig(gun_name: string): WeaponConfig?
	local cached_config = config_cache[gun_name]
	if cached_config then
		return cached_config
	end
	local config_module = gun_configs:FindFirstChild(gun_name)
	if not config_module or not config_module:IsA("ModuleScript") then
		return nil
	end
	local config = normalize_config(require(config_module))
	config_cache[gun_name] = table.freeze(config)
	return config_cache[gun_name]
end

function PlayerState.GetWeaponState(player: Player, gun_name: string, config: WeaponConfig): WeaponRuntimeState
	local weapons = get_required_profile(player).weapon_states
	if not weapons[gun_name] then
		weapons[gun_name] = {
			magazine = config.magazine_size,
			reserve = config.reserve_ammo,
			last_fire_time = 0,
			spread_heat = 0,
			last_spread_update = 0,
			reloading = false,
		}
	end
	return weapons[gun_name]
end

function PlayerState.Start(players: Players, gun_configs_folder: Folder, normalize: NormalizeConfig)
	gun_configs = gun_configs_folder
	normalize_config = normalize

	players.PlayerAdded:Connect(get_required_profile)
	players.PlayerRemoving:Connect(function(player)
		local active_load = loading_players[player]
		if active_load then
			active_load.Event:Wait()
		end
		if not close_player_session(player) then
			warn("Player profile retained because final save failed", player.UserId)
		end
		heartbeat_due_at[player] = nil
		heartbeat_in_flight[player] = nil
	end)

	game:BindToClose(function()
		local pending_count = 0
		local all_complete = Instance.new("BindableEvent")
		for player in states do
			pending_count += 1
			task.spawn(function(closing_player)
				close_player_session(closing_player)
				pending_count -= 1
				if pending_count == 0 then
					all_complete:Fire()
				end
			end, player)
		end
		if pending_count > 0 then
			all_complete.Event:Wait()
		end
		all_complete:Destroy()
	end)

	task.spawn(function()
		while true do
			task.wait(SAVE_FLUSH_INTERVAL)
			PlayerSaveQueue.Flush(save_if_dirty)
		end
	end)

	task.spawn(function()
		while true do
			task.wait(1)
			local now = os.clock()
			for player, due_at in heartbeat_due_at do
				if due_at <= now and not heartbeat_in_flight[player] then
					heartbeat_in_flight[player] = true
					heartbeat_due_at[player] = now + SESSION_HEARTBEAT_RETRY_INTERVAL
					task.spawn(renew_player_session, player)
				end
			end
		end
	end)

	for _, player in players:GetPlayers() do
		get_required_profile(player)
	end
end

return PlayerState
