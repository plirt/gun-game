local ShopState = {}
ShopState.__index = ShopState

local CELL_SIZE = 44
local CELL_GAP = 2
local DEFAULT_GRID_COLUMNS = 7
local DEFAULT_GRID_ROWS = 7

local function immutable_copy(value)
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for key, nested_value in value do
		copy[key] = immutable_copy(nested_value)
	end
	return table.freeze(copy)
end

export type WeaponData = {
	id: string,
	display_name: string,
	category: string?,
	width: number?,
	height: number?,
	price: number?,
	rarity: string?,
}
export type BackpackItem = {
	gun_id: string,
	x: number,
	y: number,
	width: number?,
	height: number?,
}
export type ShopSnapshot = {
	catalog: { WeaponData }?,
	shop: { string }?,
	backpack: { BackpackItem }?,
	inventory: { string }?,
	loadout: { [number]: string }?,
	attachments: { [string]: { [string]: string } }?,
	backpack_columns: number?,
	backpack_rows: number?,
	server_time: number?,
	rotation_ends_at: number?,
	cash: number?,
	message: string?,
}
type UiFlow = {
	IsMenuOpen: (UiFlow) -> boolean,
}
type WeaponSessionView = {
	ReplaceWeaponAttachments: (WeaponSessionView, { [string]: { [string]: string } }) -> (),
	GetActiveSlot: (WeaponSessionView) -> number?,
}
export type Dependencies = {
	player: { UserId: number },
	shop_request_remote: RemoteFunction,
	shop_updated_remote: RemoteEvent,
	ui_flow: UiFlow,
	weapon_session: WeaponSessionView,
	equip_slot: (number, boolean?) -> boolean,
	is_dragging: () -> boolean,
	render: () -> (),
}

function ShopState.New(dependencies: Dependencies)
	return setmetatable({
		dependencies = dependencies,
		shop_snapshot = nil :: ShopSnapshot?,
		snapshot_view = nil :: ShopSnapshot?,
		state_received_at = os.time(),
		status_message = "",
		grid_columns = DEFAULT_GRID_COLUMNS,
		grid_rows = DEFAULT_GRID_ROWS,
		auto_equipped = false,
		running = false,
		connections = {},
	}, ShopState)
end

function ShopState:GetSnapshot(): ShopSnapshot?
	local snapshot = self.shop_snapshot
	if not snapshot then
		return nil
	end
	if not self.snapshot_view then
		self.snapshot_view = immutable_copy(snapshot)
	end
	return self.snapshot_view
end

function ShopState:GetStatus(): string
	return self.status_message
end

function ShopState:SetStatus(message: string)
	self.status_message = message
end

function ShopState:GetGridMetrics(): (number, number, number, number)
	return CELL_SIZE, CELL_GAP, self.grid_columns, self.grid_rows
end

function ShopState:Catalog()
	local by_id = {}
	local snapshot = self.shop_snapshot
	if snapshot then
		for _, weapon in snapshot.catalog or {} do
			by_id[weapon.id] = weapon
		end
	end
	return by_id
end

function ShopState:WeaponData(gun_id: string)
	return self:Catalog()[gun_id] or {
		id = gun_id,
		display_name = gun_id,
		width = 1,
		height = 1,
		price = 0,
		rarity = "",
	}
end

function ShopState:WeaponName(gun_id: string?): string
	return gun_id and gun_id ~= "" and self:WeaponData(gun_id).display_name or "Empty"
end

function ShopState:BackpackMap()
	local map = {}
	local snapshot = self.shop_snapshot
	if snapshot then
		for _, item in snapshot.backpack or {} do
			map[item.gun_id] = item
		end
	end
	return map
end

function ShopState:Owns(gun_id: string): boolean
	local snapshot = self.shop_snapshot
	if not snapshot then
		return false
	end
	for _, owned_id in snapshot.inventory or {} do
		if owned_id == gun_id then
			return true
		end
	end
	return false
end

function ShopState:IsPacked(gun_id: string): boolean
	return self:BackpackMap()[gun_id] ~= nil
end

function ShopState:ServerNow(): number
	local snapshot = self.shop_snapshot
	return snapshot
		and ((snapshot.server_time or os.time()) + (os.time() - self.state_received_at))
		or os.time()
end

function ShopState:FormatTime(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

function ShopState:GridPixelSize(cells: number): number
	return cells * CELL_SIZE + math.max(cells - 1, 0) * CELL_GAP
end

function ShopState:RemoveBackpackItem(gun_id: string)
	local snapshot = self.shop_snapshot
	if not snapshot or type(snapshot.backpack) ~= "table" then
		return
	end
	for index = #snapshot.backpack, 1, -1 do
		if snapshot.backpack[index].gun_id == gun_id then
			table.remove(snapshot.backpack, index)
			self.snapshot_view = nil
		end
	end
end

function ShopState:PlaceBackpackItem(gun_id: string, x: number, y: number)
	local snapshot = self.shop_snapshot
	if not snapshot then
		return
	end
	snapshot.backpack = snapshot.backpack or {}
	self:RemoveBackpackItem(gun_id)
	table.insert(snapshot.backpack, { gun_id = gun_id, x = x, y = y })
	self.snapshot_view = nil
end

function ShopState:Request(action: string?, payload)
	local dependencies = self.dependencies
	local ok, result = pcall(function()
		return dependencies.shop_request_remote:InvokeServer(action or "GetState", payload or {})
	end)
	if ok and type(result) == "table" then
		self.shop_snapshot = result
		self.snapshot_view = nil
		if type(result.attachments) == "table" then
			dependencies.weapon_session:ReplaceWeaponAttachments(result.attachments)
		end
		self.grid_columns = result.backpack_columns or self.grid_columns
		self.grid_rows = result.backpack_rows or self.grid_rows
		self.state_received_at = os.time()
		if result.message and result.message ~= "" then
			self.status_message = result.message
		end
	else
		self.status_message = "Shop unavailable."
	end
	if not self.auto_equipped and not dependencies.ui_flow:IsMenuOpen() then
		self.auto_equipped = true
		task.defer(dependencies.equip_slot, dependencies.weapon_session:GetActiveSlot() or 1, true)
	end
	dependencies.render()
end

function ShopState:ApplyShopUpdate(reason, value, authoritative_cash)
	local snapshot = self.shop_snapshot
	if type(authoritative_cash) == "number" and snapshot then
		snapshot.cash = math.max(0, math.floor(authoritative_cash))
		self.snapshot_view = nil
		self.dependencies.render()
		return
	end
	if (reason == "KillReward" or reason == "NpcKillReward") and type(value) == "number" and snapshot then
		snapshot.cash = math.max(0, math.floor((snapshot.cash or 0) + value))
		self.snapshot_view = nil
		self.dependencies.render()
		return
	end
	if reason == "RotationChanged" then
		local refresh_delay = (self.dependencies.player.UserId % 10) * 0.1
		task.delay(refresh_delay, function()
			self:Request("GetState")
		end)
		return
	end
	self:Request("GetState")
end

function ShopState:Start()
	if self.running then
		return
	end
	self.running = true
	table.insert(self.connections, self.dependencies.shop_updated_remote.OnClientEvent:Connect(function(reason, value, authoritative_cash)
		self:ApplyShopUpdate(reason, value, authoritative_cash)
	end))
	task.spawn(function()
		self:Request("GetState")
		while self.running do
			task.wait(1)
			local snapshot = self.shop_snapshot
			if snapshot then
				local remaining = (snapshot.rotation_ends_at or os.time()) - self:ServerNow()
				if remaining <= 0 then
					self:Request("GetState")
				elseif not self.dependencies.is_dragging() then
					self.dependencies.render()
				end
			end
		end
	end)
end

function ShopState:Destroy()
	self.running = false
	for _, connection in self.connections do
		connection:Disconnect()
	end
	table.clear(self.connections)
end

return ShopState
