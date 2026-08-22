return function(test_context)
	local UiFlowState = require(game.StarterPlayer.StarterPlayerScripts.Client.Main.UiFlowState)
	local expect = test_context.expect

	-- A fresh UI flow owner reaches gameplay without an application facade.
	test_context.Test("flow transitions independently into gameplay", function()
		local ui_flow = UiFlowState.New()
		expect.Truthy(ui_flow:Set("spawning"))
		expect.Truthy(ui_flow:Set("alive"))
		expect.Truthy(ui_flow:CanAcceptWeaponInput())
		expect.Falsy(ui_flow:GetSnapshot().menu_open)
	end)

	-- Presentation snapshots cannot mutate the flow owner's invariants.
	test_context.Test("snapshots do not expose mutable owner state", function()
		local ui_flow = UiFlowState.New()
		local snapshot = ui_flow:GetSnapshot()
		snapshot.menu_open = false
		snapshot.flow = "alive"
		expect.Truthy(ui_flow:IsMenuOpen())
		expect.Falsy(ui_flow:CanAcceptWeaponInput())
		expect.Equal(ui_flow:GetSnapshot().flow, "first_join")
	end)

	-- Each blocking presentation mode disables weapon input through one policy owner.
	test_context.Test("menu views centrally block weapon input", function()
		local ui_flow = UiFlowState.New()
		ui_flow:OpenMenuView("inventory")
		expect.Falsy(ui_flow:CanAcceptWeaponInput())
		expect.Truthy(ui_flow:IsShopOpen())
		ui_flow:Set("spawning")
		ui_flow:Set("alive")
		expect.Truthy(ui_flow:CanAcceptWeaponInput())
	end)

	-- Movement eligibility uses the same focused UI owner without requiring weapon state.
	test_context.Test("movement input follows presentation blocking", function()
		local ui_flow = UiFlowState.New()
		expect.Falsy(ui_flow:CanAcceptMovementInput())
		ui_flow:Set("spawning")
		expect.Truthy(ui_flow:CanAcceptMovementInput())
		ui_flow:Set("menu")
		expect.Falsy(ui_flow:CanAcceptMovementInput())
	end)

	-- Invalid lifecycle transitions leave the owner unchanged.
	test_context.Test("invalid transitions preserve the current flow", function()
		local ui_flow = UiFlowState.New()
		expect.Falsy(ui_flow:Set("alive"))
		expect.Equal(ui_flow:GetSnapshot().flow, "first_join")
	end)
end
