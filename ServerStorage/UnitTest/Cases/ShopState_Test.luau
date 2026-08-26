return function(test_context)
	local ShopState = require(game.StarterPlayer.StarterPlayerScripts.Client.Main.ShopState)
	local expect = test_context.expect

	local function create_state(snapshot, on_request)
		local render_calls = 0
		local state = ShopState.New({
			player = { UserId = 1 },
			shop_request_remote = {
				InvokeServer = function(_, action, payload)
					if on_request then
						on_request(action, payload)
					end
					return snapshot
				end,
			},
			shop_updated_remote = {},
			ui_flow = {
				IsMenuOpen = function()
					return true
				end,
			},
			weapon_session = {
				ReplaceWeaponAttachments = function() end,
				GetActiveSlot = function()
					return 1
				end,
			},
			equip_slot = function()
				return true
			end,
			is_dragging = function()
				return false
			end,
			render = function()
				render_calls += 1
			end,
		})
		state:Request("GetState")
		return state, function()
			return render_calls
		end
	end

	-- Presentation snapshots are deeply immutable and cached between owner mutations.
	test_context.Test("shop views cannot mutate owner state", function()
		local state = create_state({
			cash = 100,
			loadout = { [1] = "GLOCK" },
			backpack = { { gun_id = "GLOCK", x = 1, y = 1 } },
		})
		local view = state:GetSnapshot()
		expect.Equal(view, state:GetSnapshot())
		expect.Throws(function()
			view.cash = 0
		end)
		expect.Throws(function()
			view.loadout[1] = "MUTATED"
		end)
		expect.Throws(function()
			view.backpack[1].x = 99
		end)
		expect.Equal(state:GetSnapshot().cash, 100)
		expect.Equal(state:GetSnapshot().loadout[1], "GLOCK")
	end)

	-- The client consumes the server\'s lowercase catalog contract, including utility category data.
	test_context.Test("server catalog metadata drives utility presentation", function()
		local state = create_state({
			catalog = {
				{ id = "GRENADE", display_name = "Frag Grenade", category = "utility" },
			},
		})
		local weapon = state:WeaponData("GRENADE")
		expect.Equal(weapon.display_name, "Frag Grenade")
		expect.Equal(weapon.category, "utility")
	end)

	-- Purchase requests preserve the action and item identity across the remote boundary.
	test_context.Test("purchase requests forward the selected catalog item", function()
		local requested_action
		local requested_payload
		local state = create_state({ cash = 750 }, function(action, payload)
			requested_action = action
			requested_payload = payload
		end)
		state:Request("BuyGun", { gun_id = "REMINGTON" })
		expect.Equal(requested_action, "BuyGun")
		expect.Equal(requested_payload.gun_id, "REMINGTON")
		expect.Equal(state:GetSnapshot().cash, 750)
	end)

	-- Cash updates invalidate the cached view while preserving older snapshots.
	test_context.Test("authoritative cash updates publish a new immutable view", function()
		local state, get_render_calls = create_state({ cash = 100 })
		local old_view = state:GetSnapshot()
		state:ApplyShopUpdate("KillReward", 25)
		local new_view = state:GetSnapshot()
		expect.Falsy(old_view == new_view)
		expect.Equal(old_view.cash, 100)
		expect.Equal(new_view.cash, 125)
		expect.Equal(get_render_calls(), 2)
	end)

	-- Optimistic backpack operations also invalidate the cached presentation view.
	test_context.Test("backpack owner operations publish updated views", function()
		local state = create_state({
			backpack = { { gun_id = "GLOCK", x = 1, y = 1 } },
		})
		local old_view = state:GetSnapshot()
		state:PlaceBackpackItem("GLOCK", 3, 4)
		local new_view = state:GetSnapshot()
		expect.Falsy(old_view == new_view)
		expect.Equal(old_view.backpack[1].x, 1)
		expect.Equal(new_view.backpack[1].x, 3)
		expect.Equal(new_view.backpack[1].y, 4)
	end)
end
