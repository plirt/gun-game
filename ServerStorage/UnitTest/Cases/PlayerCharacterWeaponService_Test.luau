local Main = game:GetService("ServerScriptService").Server.Main

local PlayerCharacterWeaponService = require(Main.PlayerCharacterWeaponService)

local function create_signal()
	local bindable = Instance.new("BindableEvent")
	return {
		Connect = function(_, callback)
			return bindable.Event:Connect(callback)
		end,
	}, bindable
end

return function(test_context)
	local expect = test_context.expect

	-- The server death binding resets per-life ammo before clearing the equipped model.
	test_context.Test("character death resets weapon runtime exactly once", function()
		local died, died_bindable = create_signal()
		local humanoid = { Died = died }
		local character = {
			FindFirstChildOfClass = function(_, class_name)
				return class_name == "Humanoid" and humanoid or nil
			end,
			FindFirstChild = function()
				return nil
			end,
		}

		local character_added, character_added_bindable = create_signal()
		local player_added, player_added_bindable = create_signal()
		local player_removing, player_removing_bindable = create_signal()
		local equip_event, equip_event_bindable = create_signal()
		local player = {
			Character = character,
			CharacterAdded = character_added,
			GetAttribute = function()
				return nil
			end,
		}
		local players = {
			GetPlayers = function()
				return { player }
			end,
			PlayerAdded = player_added,
			PlayerRemoving = player_removing,
		}
		local reset_calls = 0
		local reset_player
		PlayerCharacterWeaponService.Setup(
			players,
			Instance.new("Folder"),
			{ OnServerEvent = equip_event },
			function(dead_player)
				reset_calls += 1
				reset_player = dead_player
			end
		)

		died_bindable:Fire()
		task.wait()
		expect.Equal(reset_calls, 1)
		expect.Equal(reset_player, player)

		died_bindable:Destroy()
		character_added_bindable:Destroy()
		player_added_bindable:Destroy()
		player_removing_bindable:Destroy()
		equip_event_bindable:Destroy()
	end)
end
