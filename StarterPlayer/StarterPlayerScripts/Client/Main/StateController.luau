local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GunStateMachine = require(ReplicatedStorage.Modules.Client.GunStateMachine)

local StateController = {}

function StateController.Setup(scope)
	function scope.Catalog()
		local by_id = {}
		if scope.shop_state then
			for _, weapon in scope.shop_state.Catalog or {} do
				by_id[weapon.id] = weapon
			end
		end
		return by_id
	end

	function scope.WeaponData(gun_id)
		return scope.Catalog()[gun_id] or { id = gun_id, display_name = gun_id, width = 1, height = 1, price = 0, rarity = "" }
	end

	function scope.WeaponName(gun_id)
		return gun_id and gun_id ~= "" and scope.WeaponData(gun_id).display_name or "Empty"
	end

	function scope.BackpackMap()
		local map = {}
		if scope.shop_state then
			for _, item in scope.shop_state.backpack or {} do
				map[item.gun_id] = item
			end
		end
		return map
	end

	function scope.Owns(gun_id)
		if not scope.shop_state then
			return false
		end
		for _, owned_id in scope.shop_state.inventory or {} do
			if owned_id == gun_id then
				return true
			end
		end
		return false
	end

	function scope.IsPacked(gun_id)
		return scope.BackpackMap()[gun_id] ~= nil
	end

	function scope.ServerNow()
		return scope.shop_state and ((scope.shop_state.server_time or os.time()) + (os.time() - scope.state_received_at)) or os.time()
	end

	function scope.FormatTime(seconds)
		seconds = math.max(0, math.floor(seconds))
		return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
	end

	function scope.GridPixelSize(cells)
		return cells * scope.CELL_SIZE + math.max(cells - 1, 0) * scope.CELL_GAP
	end

	function scope.RequestState(action, payload)
		local ok, result = pcall(function()
			return scope.remotes.ShopRequest:InvokeServer(action or "GetState", payload or {})
		end)
		if ok and type(result) == "table" then
			scope.shop_state = result
			scope.weapon_attachments = type(result.attachments) == "table" and result.attachments or scope.weapon_attachments
			scope.GRID_COLUMNS = result.backpack_columns or scope.GRID_COLUMNS
			scope.GRID_ROWS = result.backpack_rows or scope.GRID_ROWS
			scope.state_received_at = os.time()
			if result.message and result.message ~= "" then
				scope.status_message = result.message
			end
		else
			scope.status_message = "Shop unavailable."
		end
		if not scope.auto_equipped and not scope.menu_open and scope.EquipSlot then
			scope.auto_equipped = true
			task.defer(function()
				scope.EquipSlot(scope.active_slot or 1, true)
			end)
		end
		if scope.Render then
			scope.Render()
		end
	end
end

function StateController.Start(scope)
	local weapon_state_remote = scope.remotes:WaitForChild("WeaponState")
	weapon_state_remote.OnClientEvent:Connect(function(payload)
		if type(payload) ~= "table" or type(payload.gun_name) ~= "string" then
			return
		end
		local manager = scope.managers[payload.gun_name]
		if not manager or manager.destroyed then
			return
		end
		local sequence = payload.sequence
		if type(sequence) ~= "number" or sequence <= (manager.last_server_weapon_sequence or 0) then
			return
		end
		manager.last_server_weapon_sequence = sequence
		if type(payload.magazine) == "number" then
			manager.magazine = math.max(0, math.floor(payload.magazine))
		end
		if type(payload.reserve) == "number" then
			manager.reserve = math.max(0, math.floor(payload.reserve))
		end
		if payload.reloading ~= true and manager.reloading then
			manager.reload_token += 1
			manager.reloading = false
			GunStateMachine.Set(manager, "idle")
		end
	end)


	scope.remotes.ShopUpdated.OnClientEvent:Connect(function(reason, value, authoritative_cash)
		if type(authoritative_cash) == "number" and scope.shop_state then
			scope.shop_state.cash = math.max(0, math.floor(authoritative_cash))
			if scope.Render then
				scope.Render()
			end
			return
		end
		if (reason == "KillReward" or reason == "NpcKillReward")
			and type(value) == "number"
			and scope.shop_state
		then
			scope.shop_state.cash = math.max(0, math.floor((scope.shop_state.cash or 0) + value))
			if scope.Render then
				scope.Render()
			end
			return
		end
		if reason == "RotationChanged" then
			local refresh_delay = (scope.player.UserId % 10) * 0.1
			task.delay(refresh_delay, scope.RequestState, "GetState")
			return
		end
		scope.RequestState("GetState")
	end)

	task.spawn(function()
		scope.RequestState("GetState")
		while true do
			task.wait(1)
			if scope.shop_state then
				local remaining = (scope.shop_state.rotation_ends_at or os.time()) - scope.ServerNow()
				if remaining <= 0 then
					scope.RequestState("GetState")
				elseif scope.Render and not scope.dragging then
					scope.Render()
				end
			end
		end
	end)
end
return StateController
