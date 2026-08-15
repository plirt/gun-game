return function(test_context)
	local UiStateMachine = require(game.StarterPlayer.StarterPlayerScripts.Client.Main.UiStateMachine)
	local expect = test_context.expect

	test_context.Test("valid transitions update only UI flow state", function()
		local state = {
			ui_flow_state = "first_join",
			menu_open = true,
			shop_open = false,
			attachments_open = false,
			menu_unlocked_by_death = true,
			respawn_menu_pending = false,
		}
		local flow = UiStateMachine.New(state)
		expect.Truthy(flow:Set("spawning"))
		expect.Truthy(flow:Set("alive"))
		expect.Truthy(flow:CanAcceptWeaponInput())
	end)

	test_context.Test("invalid transitions leave state unchanged", function()
		local state = {
			ui_flow_state = "first_join",
			menu_open = true,
			shop_open = false,
			attachments_open = false,
			menu_unlocked_by_death = true,
			respawn_menu_pending = false,
		}
		local flow = UiStateMachine.New(state)
		expect.Falsy(flow:Set("alive"))
		expect.Equal(state.ui_flow_state, "first_join")
	end)
end
