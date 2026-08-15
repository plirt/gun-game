local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AttachmentEffects = require(ReplicatedStorage.Modules.Shared.AttachmentEffects)
local GunCatalog = require(ReplicatedStorage.Modules.Shared.GunCatalog)
local LoadoutSlots = require(ReplicatedStorage.Modules.Shared.LoadoutSlots)
local PlayerState = require(script.Parent.PlayerState)
local RemoteRateLimiter = require(script.Parent.RemoteRateLimiter)
local ServerConstants = require(script.Parent.ServerConstants)

local ShopService = {}

type Economy = {
	GetBalance: (self: Economy, player: Player) -> number,
	TrySpendCash: (self: Economy, player: Player, amount: number, reason: string) -> {
		success: boolean,
		reason: string?,
	},
}

local shop_remote_limiter = RemoteRateLimiter.New(ServerConstants.SHOP_REMOTE_RATE, ServerConstants.SHOP_REMOTE_BURST)

local function footprints_overlap(a_x, a_y, a_w, a_h, b_x, b_y, b_w, b_h)
	return a_x < b_x + b_w and b_x < a_x + a_w and a_y < b_y + b_h and b_y < a_y + a_h
end

local function can_place_backpack_item(snapshot, gun_id, x, y)
	local weapon = GunCatalog.GetWeapon(gun_id)
	if not weapon then
		return false, "Unknown gun."
	end
	if x < 1
		or y < 1
		or x + weapon.width - 1 > ServerConstants.BACKPACK_COLUMNS
		or y + weapon.height - 1 > ServerConstants.BACKPACK_ROWS
	then
		return false, "That does not fit there."
	end
	for placed_id, placement in snapshot.backpack do
		if placed_id ~= gun_id then
			local placed_weapon = GunCatalog.GetWeapon(placed_id)
			local placed_width = placed_weapon and placed_weapon.width or 1
			local placed_height = placed_weapon and placed_weapon.height or 1
			if footprints_overlap(x, y, weapon.width, weapon.height, placement.x, placement.y, placed_width, placed_height) then
				return false, "Something is already there."
			end
		end
	end
	return true, ""
end

local function serialize_state(player: Player, ok: boolean?, message: string?)
	local snapshot = PlayerState.GetSnapshot(player)
	local inventory = {}
	for _, weapon in GunCatalog.GetAll() do
		if snapshot.inventory[weapon.id] then
			table.insert(inventory, weapon.id)
		end
	end
	local backpack = {}
	for gun_id, placement in snapshot.backpack do
		local weapon = GunCatalog.GetWeapon(gun_id)
		if weapon and snapshot.inventory[gun_id] then
			table.insert(backpack, {
				gun_id = gun_id,
				x = placement.x,
				y = placement.y,
				width = weapon.width,
				height = weapon.height,
			})
		end
	end
	return {
		ok = ok ~= false,
		message = message or "",
		cash = snapshot.cash,
		inventory = inventory,
		backpack = backpack,
		attachments = snapshot.attachments,
		backpack_columns = ServerConstants.BACKPACK_COLUMNS,
		backpack_rows = ServerConstants.BACKPACK_ROWS,
		loadout = {
			snapshot.loadout[1] or "",
			snapshot.loadout[2] or "",
			snapshot.loadout[3] or "",
		},
		shop = GunCatalog.GetShop(os.time()),
		catalog = GunCatalog.SerializePublic(),
		rotation_ends_at = GunCatalog.GetRotationEndsAt(os.time()),
		server_time = os.time(),
	}
end

local function handle_buy_gun(economy: Economy, player: Player, payload)
	local gun_id = payload.gun_id
	local weapon = type(gun_id) == "string" and GunCatalog.GetWeapon(gun_id) or nil
	if not weapon then
		return serialize_state(player, false, "That gun does not exist.")
	end
	if PlayerState.HasItem(player, gun_id) then
		return serialize_state(player, false, "Already owned.")
	end
	if not GunCatalog.IsInShop(gun_id, os.time()) then
		return serialize_state(player, false, "That gun is not in this rotation.")
	end
	if weapon.price > 0 then
		local transaction = economy:TrySpendCash(player, weapon.price, "ShopPurchase")
		if not transaction.success then
			local message = transaction.reason == "insufficient_funds" and "Not enough cash." or "Purchase unavailable."
			return serialize_state(player, false, message)
		end
	end
	PlayerState.GrantItem(player, gun_id)
	return serialize_state(player, true, weapon.display_name .. " added to inventory.")
end

local function handle_set_loadout(player: Player, payload)
	local snapshot = PlayerState.GetSnapshot(player)
	local slot = tonumber(payload.slot)
	local gun_id = payload.gun_id
	local slot_info = LoadoutSlots.Get(slot)
	if not slot_info then
		return serialize_state(player, false, "Invalid slot.")
	end
	if gun_id == nil or gun_id == "" then
		PlayerState.UpdateLoadout(player, { [slot] = "" })
		return serialize_state(player, true, "Slot cleared.")
	end
	if type(gun_id) ~= "string" or not snapshot.inventory[gun_id] then
		return serialize_state(player, false, "You do not own that item.")
	end
	local weapon = GunCatalog.GetWeapon(gun_id)
	local category = weapon and weapon.category or "firearm"
	if not LoadoutSlots.Accepts(slot, category) then
		return serialize_state(player, false, "That item does not fit this slot.")
	end
	if not snapshot.backpack[gun_id] then
		return serialize_state(player, false, "Put it in your backpack first.")
	end

	local assignments = { [slot] = gun_id }
	local other_slot = LoadoutSlots.FindOtherSlot(slot, category)
	local displaced_gun_id = snapshot.loadout[slot]
	if other_slot and snapshot.loadout[other_slot] == gun_id then
		assignments[other_slot] = ""
	end
	if other_slot
		and displaced_gun_id
		and displaced_gun_id ~= ""
		and displaced_gun_id ~= gun_id
		and snapshot.backpack[displaced_gun_id]
	then
		assignments[other_slot] = displaced_gun_id
	end
	PlayerState.UpdateLoadout(player, assignments)
	return serialize_state(player, true, "Loadout updated.")
end

local function handle_place_backpack(player: Player, payload)
	local snapshot = PlayerState.GetSnapshot(player)
	local gun_id = payload.gun_id
	local x = tonumber(payload.x)
	local y = tonumber(payload.y)
	local weapon = type(gun_id) == "string" and GunCatalog.GetWeapon(gun_id) or nil
	if not weapon or not snapshot.inventory[gun_id] then
		return serialize_state(player, false, "You do not own that gun.")
	end
	if not x or not y then
		return serialize_state(player, false, "Invalid placement.")
	end
	x = math.floor(x)
	y = math.floor(y)
	local can_place, reason = can_place_backpack_item(snapshot, gun_id, x, y)
	if not can_place then
		return serialize_state(player, false, reason)
	end
	PlayerState.PlaceBackpackItem(player, gun_id, x, y)
	return serialize_state(player, true, weapon.display_name .. " packed.")
end

local function handle_set_attachment(player: Player, payload)
	local gun_id = payload.gun_id
	local attachment_type = payload.attachment_type
	local attachment_name = payload.attachment_name
	if type(gun_id) ~= "string" or not PlayerState.HasItem(player, gun_id) then
		return serialize_state(player, false, "You do not own that gun.")
	end
	if type(attachment_type) ~= "string" or attachment_type == "" then
		return serialize_state(player, false, "Invalid attachment slot.")
	end
	if attachment_name ~= nil and type(attachment_name) ~= "string" then
		return serialize_state(player, false, "Invalid attachment.")
	end
	if attachment_name and attachment_name ~= "" and not AttachmentEffects.IsValidForSlot(attachment_type, attachment_name) then
		return serialize_state(player, false, "That attachment does not fit this slot.")
	end
	PlayerState.SetAttachment(player, gun_id, attachment_type, attachment_name)
	return serialize_state(player, true, "Attachments updated.")
end

local function handle_remove_backpack(player: Player, payload)
	local gun_id = payload.gun_id
	if type(gun_id) ~= "string" then
		return serialize_state(player, false, "Invalid gun.")
	end
	PlayerState.RemoveBackpackItem(player, gun_id)
	return serialize_state(player, true, "Removed from backpack.")
end

function ShopService.Start(shop_request: RemoteFunction, shop_updated: RemoteEvent, economy: Economy)
	shop_request.OnServerInvoke = function(player, action, payload)
		if not RemoteRateLimiter.Allow(shop_remote_limiter, player) then
			return nil
		end
		action = type(action) == "string" and action or "GetState"
		payload = type(payload) == "table" and payload or {}
		if action == "BuyGun" then
			return handle_buy_gun(economy, player, payload)
		elseif action == "SetLoadout" then
			return handle_set_loadout(player, payload)
		elseif action == "PlaceBackpack" then
			return handle_place_backpack(player, payload)
		elseif action == "RemoveBackpack" then
			return handle_remove_backpack(player, payload)
		elseif action == "SetAttachment" then
			return handle_set_attachment(player, payload)
		end
		return serialize_state(player, true, "")
	end

	task.spawn(function()
		local last_rotation = GunCatalog.GetRotationIndex(os.time())
		while true do
			task.wait(1)
			local rotation = GunCatalog.GetRotationIndex(os.time())
			if rotation ~= last_rotation then
				last_rotation = rotation
				shop_updated:FireAllClients("RotationChanged")
			end
		end
	end)
end

return ShopService
