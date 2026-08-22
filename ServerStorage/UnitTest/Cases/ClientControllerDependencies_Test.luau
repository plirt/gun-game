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

	-- Loadout equip orchestration works with focused state, policy, factory, and command fakes.
	test_context.Test("loadout controller equips through focused collaborators", function()
		local ui_flow = UiFlowState.New()
		ui_flow:Set("spawning")
		ui_flow:Set("alive")
		local weapon_session = WeaponSession.New()
		local factory_calls = 0
		local render_calls = 0
		local sync_calls = 0
		local reported_gun_id
		local reported_equipped
		local manager = {
			destroyed = false,
			equipping = false,
			unequipping = false,
			reload_token = 0,
			config = {},
			CanAcceptInput = function() return true end,
			Reload = function() return true end,
			CommandTarget = function() return true end,
			BeginFire = function() return true end,
			EndFire = function() end,
			BeginAim = function() return true end,
			EndAim = function() end,
			Equip = function() return true end,
			Unequip = function() return true end,
			SetAttachment = function() return true end,
			RemoveAttachment = function() end,
			Destroy = function() end,
		}
		local loadout_state = {
			GetSnapshot = function()
				return { loadout = { [1] = "TEST" } }
			end,
			SetStatus = function() end,
		}
		local controller = LoadoutController.New({
			gun_factory = {
				Create = function()
					factory_calls += 1
					return manager
				end,
			},
			weapon_session = weapon_session,
			loadout_state = loadout_state,
			ui_flow = ui_flow,
			gameplay_policy = {
				GetEquipBlockReason = function() return nil end,
				IsCharacterAlive = function() return true end,
			},
			utility = {
				Equip = function() return false end,
				Unequip = function() end,
			},
			report_weapon_equipped = function(gun_id, equipped)
				reported_gun_id = gun_id
				reported_equipped = equipped
			end,
			start_mission = function() end,
			sync_mouse = function()
				sync_calls += 1
			end,
			render = function()
				render_calls += 1
			end,
		})
		expect.Truthy(controller:EquipSlot(1))
		expect.Equal(factory_calls, 1)
		expect.Equal(weapon_session:GetActiveGunId(), "TEST")
		expect.Equal(reported_gun_id, "TEST")
		expect.Truthy(reported_equipped)
		expect.Equal(sync_calls, 1)
		expect.Equal(render_calls, 1)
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

	-- Every project-owned client module excludes facade, string-scope, and unknown-self contracts.
	test_context.Test("client modules exclude runtime service locator architecture", function()
		local vendor_root = MainFolder:FindFirstChild("Vide")
		for _, module in MainFolder:GetDescendants() do
			if not module:IsA("ModuleScript") or vendor_root and module:IsDescendantOf(vendor_root) then
				continue
			end
			for _, forbidden in {
				"BindFacade",
				"BindScope",
				"mutable_state_keys",
				"local application",
				"bind_scope",
				"self: unknown",
			} do
				expect.Falsy(
					string.find(module.Source, forbidden, 1, true),
					module:GetFullName() .. " must not use " .. forbidden
				)
			end
		end
		expect.Equal(game.ReplicatedStorage.Modules.Shared.Framework:FindFirstChild("StateStore"), nil)
		expect.Truthy(MainFolder:FindFirstChild("UiFlowState"))
		expect.Truthy(MainFolder:FindFirstChild("WeaponSession"))
		expect.Truthy(MainFolder:FindFirstChild("ShopState"))
		expect.Falsy(string.find(MainFolder.Source, "GetManagers", 1, true))
		expect.Falsy(string.find(MainFolder.Source, "get_grenade_controller", 1, true))
	end)
end
