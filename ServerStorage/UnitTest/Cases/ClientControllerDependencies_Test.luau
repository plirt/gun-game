local MainFolder = game.StarterPlayer.StarterPlayerScripts.Client.Main

local function create_signal_stub()
	return {
		Connect = function()
			return { Disconnect = function() end }
		end,
	}
end

return function(test_context)
	local UiFlowState = require(MainFolder.UiFlowState)
	local WeaponSession = require(MainFolder.WeaponSession)
	local MouseController = require(MainFolder.MouseController)
	local LoadoutController = require(MainFolder.LoadoutController)
	local LoadoutMenuController = require(MainFolder.LoadoutMenuController)
	local expect = test_context.expect

	-- Mouse policy can be substituted with focused UI and weapon owners.
	test_context.Test("mouse controller uses focused owner contracts", function()
		local ui_flow = UiFlowState.New()
		ui_flow:Set("spawning")
		ui_flow:Set("alive")
		local weapon_session = WeaponSession.New()
		local render_calls = 0
		local user_input_service = {
			MouseIconEnabled = true,
			MouseBehavior = Enum.MouseBehavior.Default,
		}
		local controller = MouseController.New(
			user_input_service,
			{ RenderStepped = create_signal_stub() },
			ui_flow,
			weapon_session,
			function()
				render_calls += 1
			end
		)
		controller:SetUnlocked(true)
		expect.Truthy(controller:IsUnlocked())
		expect.Equal(render_calls, 1)
	end)

	-- Loadout policy can evaluate eligibility using small fake dependencies.
	test_context.Test("loadout controller evaluates lifecycle without shared context", function()
		local character = Instance.new("Model")
		local humanoid = Instance.new("Humanoid")
		humanoid.Parent = character
		local ragdolled = false
		local controller = LoadoutController.New({
			gameplay_policy = {
				GetEquipBlockReason = function()
					return ragdolled and "ragdolled" or nil
				end,
				IsCharacterAlive = function()
					return humanoid.Health > 0
				end,
			},
		})
		expect.Truthy(controller:CanStartMatch())
		ragdolled = true
		expect.Falsy(controller:CanStartMatch())
		character:Destroy()
	end)

	-- Menu orchestration changes UI flow through explicit collaborators.
	test_context.Test("menu controller coordinates narrow collaborators", function()
		local ui_flow = UiFlowState.New()
		local weapon_session = WeaponSession.New()
		local sync_calls = 0
		local controller = LoadoutMenuController.New({
			ui_flow = ui_flow,
			weapon_session = weapon_session,
			loadout_state = {},
			drag_controller = { Cancel = function() end },
			attachment_modifier = {},
			unequip_utility = function() end,
			sync_mouse = function()
				sync_calls += 1
			end,
			render = function() end,
		})
		controller:OpenMenuView("inventory")
		expect.Truthy(ui_flow:IsShopOpen())
		expect.Equal(sync_calls, 1)
	end)

	-- Project-owned client composition no longer contains facade or capability declarations.
	test_context.Test("client composition excludes runtime service locator architecture", function()
		local source = MainFolder.Source
		for _, forbidden in { "BindFacade", "BindScope", "mutable_state_keys", "local application", "bind_scope" } do
			expect.Falsy(string.find(source, forbidden, 1, true))
		end
		expect.Equal(game.ReplicatedStorage.Modules.Shared.Framework:FindFirstChild("StateStore"), nil)
		expect.Truthy(MainFolder:FindFirstChild("UiFlowState"))
		expect.Truthy(MainFolder:FindFirstChild("WeaponSession"))
		expect.Truthy(MainFolder:FindFirstChild("ShopState"))
		expect.Falsy(string.find(MainFolder.Source, "GetManagers", 1, true))
		expect.Falsy(string.find(MainFolder.Source, "get_grenade_controller", 1, true))
	end)
end
