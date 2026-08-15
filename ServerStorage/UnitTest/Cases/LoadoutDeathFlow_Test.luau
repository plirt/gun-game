local StarterPlayer = game:GetService("StarterPlayer")

local LoadoutDeathFlow = require(
	StarterPlayer.StarterPlayerScripts.Client.Main.LoadoutDeathFlow
)
local LoadoutController = require(
	StarterPlayer.StarterPlayerScripts.Client.Main.LoadoutController
)

local function create_signal_stub()
	return {
		Connect = function()
			return { Disconnect = function() end }
		end,
	}
end

return function(context)
	context.Test("setup exposes the PascalCase character-gun contract", function()
		local scope = {
			death_fade_alpha = 0,
			player = {
				Character = nil,
				CharacterAdded = create_signal_stub(),
			},
			Render = function() end,
		}
		local flow = LoadoutDeathFlow.Setup(scope)
		context.expect.Equal(type(flow.HideLocalCharacterGun), "function")
		context.expect.Equal(flow.hide_local_character_gun, nil)
	end)

	context.Test("start-match equip defers the exposed hide callback", function()
		local character = Instance.new("Model")
		local humanoid = Instance.new("Humanoid")
		humanoid.Parent = character
		local viewmodel = Instance.new("Model")
		local player = {
			Character = character,
			CharacterAdded = create_signal_stub(),
		}
		local manager = {
			config = {},
			destroyed = false,
			viewmodel = viewmodel,
			Equip = function()
				return true
			end,
		}
		local weapon_equip_calls = 0
		local loadout_scope
		loadout_scope = {
			active_gun = nil,
			active_gun_id = nil,
			active_slot = nil,
			equip_request_token = 0,
			equipped = false,
			managers = {},
			menu_open = true,
			pending_utility_use = false,
			player = player,
			ragdolled = false,
			remotes = {
				MissionStart = { InvokeServer = function() return true end },
				WeaponEquip = { FireServer = function()
					weapon_equip_calls += 1
				end },
			},
			shop_state = { loadout = { [1] = "TestWeapon" } },
			ui_flow = { Set = function() end },
			weapon_attachments = { TestWeapon = {} },
			weapon_swap_token = 0,
			gun_manager = { New = function() return manager end },
			CleanupCameraViewmodels = function() end,
			Render = function() end,
			SetMenuOpen = function(value)
				loadout_scope.menu_open = value
			end,
			SyncMouse = function() end,
		}
		local death_scope = {
			death_fade_alpha = 0,
			has_spawned_once = false,
			player = player,
			replay_active = false,
			replay_capture_pending = false,
			respawn_menu_pending = false,
			Render = function() end,
			ui_flow = loadout_scope.ui_flow,
		}
		LoadoutController.Setup(loadout_scope, death_scope, {})
		context.expect.Truthy(loadout_scope.StartMatch())
		context.expect.Equal(weapon_equip_calls, 1)
		context.expect.Falsy(loadout_scope.menu_open)
		character:Destroy()
		viewmodel:Destroy()
	end)
end
