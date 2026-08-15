local DataStoreService = game:GetService("DataStoreService")

local PlayerDataStore = {}

local PlayerDataSchema = require(script.Parent.PlayerDataSchema)
type PlayerData = PlayerDataSchema.PlayerData

local STORE_NAME = "PlayerInventoryV1"
local KEY_PREFIX = "player:"
local MAX_ATTEMPTS = 4
local BASE_RETRY_DELAY = 0.8
local SESSION_LEASE_SECONDS = 120

local store = DataStoreService:GetDataStore(STORE_NAME)

local function get_player_key(player: Player): string
	return KEY_PREFIX .. tostring(player.UserId)
end

local function get_retry_delay(attempt: number): number
	return BASE_RETRY_DELAY * attempt + math.random() * 0.2
end

local function run_with_retries(callback): (boolean, any)
	local last_error = nil
	for attempt = 1, MAX_ATTEMPTS do
		local ok, result = pcall(callback)
		if ok then
			return true, result
		end
		last_error = result
		if attempt < MAX_ATTEMPTS then
			task.wait(get_retry_delay(attempt))
		end
	end
	return false, last_error
end

function PlayerDataStore.Open(player: Player, session_id: string): (boolean, any)
	local key = get_player_key(player)
	local acquired = false
	local now = os.time()
	local ok, result = run_with_retries(function()
		return store:UpdateAsync(key, function(previous_data)
			acquired = false
			local previous = type(previous_data) == "table" and previous_data or {}
			local active_session = previous.active_session
			local lease_expires_at = tonumber(previous.session_lease_expires_at) or 0
			if type(active_session) == "string"
				and active_session ~= session_id
				and lease_expires_at > now
			then
				return nil
			end
			local claimed = table.clone(previous)
			claimed.active_session = session_id
			claimed.session_lease_expires_at = now + SESSION_LEASE_SECONDS
			acquired = true
			return claimed
		end)
	end)
	if not ok then
		warn("Data session open failed for", player.UserId, result)
		return false, nil
	end
	if not acquired then
		warn("Data session already active for", player.UserId)
		return false, nil
	end
	return true, result
end

function PlayerDataStore.Renew(player: Player, session_id: string): (boolean, string?)
	local key = get_player_key(player)
	local renewed = false
	local now = os.time()
	local ok, result = run_with_retries(function()
		return store:UpdateAsync(key, function(previous_data)
			renewed = false
			if type(previous_data) ~= "table" or previous_data.active_session ~= session_id then
				return nil
			end
			local next_data = table.clone(previous_data)
			next_data.session_lease_expires_at = now + SESSION_LEASE_SECONDS
			renewed = true
			return next_data
		end)
	end)
	if not ok then
		warn("Data session renewal failed for", player.UserId, result)
		return false, "request_failed"
	end
	if not renewed then
		warn("Data session lease lost for", player.UserId)
		return false, "lease_lost"
	end
	return true, nil
end

function PlayerDataStore.Save(player: Player, session_id: string, data: PlayerData): (boolean, string?)
	local key = get_player_key(player)
	local accepted = false
	local now = os.time()
	local ok, result = run_with_retries(function()
		return store:UpdateAsync(key, function(previous_data)
			accepted = false
			local previous = type(previous_data) == "table" and previous_data or {}
			if previous.active_session ~= session_id then
				return nil
			end
			local next_data = table.clone(data)
			next_data.previous_saved_at = previous.saved_at
			next_data.active_session = session_id
			next_data.session_lease_expires_at = now + SESSION_LEASE_SECONDS
			accepted = true
			return next_data
		end)
	end)
	if not ok then
		warn("Data save failed for", player.UserId, result)
		return false, "request_failed"
	end
	if not accepted then
		warn("Data save rejected for", player.UserId)
		return false, "lease_lost"
	end
	return true, nil
end

function PlayerDataStore.SaveAndRelease(player: Player, session_id: string, data: PlayerData): (boolean, string?)
	local key = get_player_key(player)
	local accepted = false
	local ok, result = run_with_retries(function()
		return store:UpdateAsync(key, function(previous_data)
			accepted = false
			local previous = type(previous_data) == "table" and previous_data or {}
			if previous.active_session ~= session_id then
				return nil
			end
			local next_data = table.clone(data)
			next_data.previous_saved_at = previous.saved_at
			next_data.active_session = nil
			next_data.session_lease_expires_at = nil
			accepted = true
			return next_data
		end)
	end)
	if not ok then
		warn("Final data save failed for", player.UserId, result)
		return false, "request_failed"
	end
	if not accepted then
		warn("Final data save rejected for", player.UserId)
		return false, "lease_lost"
	end
	return true, nil
end

return PlayerDataStore
