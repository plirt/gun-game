return function(test_context)
	local DragController = require(game.StarterPlayer.StarterPlayerScripts.Client.Main.DragController)
	local expect = test_context.expect

	local function create_controller(mouse_position)
		local placed
		local removed
		local requested
		local refreshed = 0
		local rendered = 0
		local grid = {
			AbsolutePosition = Vector2.new(100, 100),
			AbsoluteSize = Vector2.new(320, 320),
		}
		local gui = {
			FindFirstChild = function(_, name)
				return name == "BackpackGrid" and grid or nil
			end,
		}
		local player_gui = Instance.new("Folder")
		local player = {
			WaitForChild = function(_, name)
				return name == "PlayerGui" and player_gui or nil
			end,
		}
		local loadout_state = {
			WeaponData = function()
				return { width = 1, height = 1, display_name = "Test Item" }
			end,
			GetGridMetrics = function()
				return 44, 2, 7, 7
			end,
			GridPixelSize = function(_, cells)
				return cells * 44 + math.max(cells - 1, 0) * 2
			end,
			PlaceBackpackItem = function(_, gun_id, x, y)
				placed = { gun_id = gun_id, x = x, y = y }
			end,
			RemoveBackpackItem = function(_, gun_id)
				removed = gun_id
			end,
			Request = function(_, action, payload)
				requested = { action = action, payload = payload }
			end,
		}
		local controller = DragController.New({
			player = player,
			gui = gui,
			run_service = {
				RenderStepped = {
					Connect = function()
						return { Disconnect = function() end }
					end,
				},
			},
			user_input_service = {
				GetMouseLocation = function()
					return mouse_position
				end,
			},
			loadout_state = loadout_state,
			refresh_active_weapon = function()
				refreshed += 1
			end,
			render = function()
				rendered += 1
			end,
		})
		return controller, function()
			return placed, removed, requested, refreshed, rendered
		end, player_gui
	end

	-- Dropping a stash item inside the grid publishes the rounded cell placement.
	test_context.Test("stash drops publish backpack placement", function()
		local controller, get_result, player_gui = create_controller(Vector2.new(192, 238))
		controller:StartDrag("TEST", false)
		controller:Drop()
		task.wait()
		local placed, removed, requested, refreshed, rendered = get_result()
		expect.Equal(placed.gun_id, "TEST")
		expect.Equal(placed.x, 3)
		expect.Equal(placed.y, 4)
		expect.Equal(removed, nil)
		expect.Equal(requested.action, "PlaceBackpack")
		expect.Equal(requested.payload.x, 3)
		expect.Equal(requested.payload.y, 4)
		expect.Equal(refreshed, 1)
		expect.Equal(rendered, 1)
		controller:Destroy()
		player_gui:Destroy()
	end)

	-- Dropping a packed item outside the grid publishes removal.
	test_context.Test("backpack drops outside the grid publish removal", function()
		local controller, get_result, player_gui = create_controller(Vector2.new(50, 50))
		controller:StartDrag("TEST", true)
		controller:Drop()
		task.wait()
		local placed, removed, requested, refreshed, rendered = get_result()
		expect.Equal(placed, nil)
		expect.Equal(removed, "TEST")
		expect.Equal(requested.action, "RemoveBackpack")
		expect.Equal(requested.payload.gun_id, "TEST")
		expect.Equal(refreshed, 1)
		expect.Equal(rendered, 1)
		controller:Destroy()
		player_gui:Destroy()
	end)
end
