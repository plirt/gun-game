local StarterPlayer = game:GetService("StarterPlayer")

local InputController = require(StarterPlayer.StarterPlayerScripts.Client.Main.InputController)

return function(context)
	context.Test("physical bindings can change without changing semantic handlers", function()
		local press_count = 0
		local controller = InputController.New({
			GetFocusedTextBox = function()
				return nil
			end,
		}, {
			Fire = {
				key_codes = { Enum.KeyCode.F },
				context = "gameplay",
			},
		}, {
			Fire = {
				Pressed = function()
					press_count += 1
				end,
			},
		}, function()
			return true
		end)

		context.expect.Truthy(controller:Rebind("Fire", { Enum.KeyCode.G }))
		local bindings = controller.actions.Fire:GetChildren()
		context.expect.Equal(#bindings, 1)
		context.expect.Equal(bindings[1].KeyCode, Enum.KeyCode.G)
		context.expect.Equal(press_count, 0)
		context.expect.Falsy(controller:Rebind("Fire", {}))
		context.expect.Falsy(controller:Rebind("Missing", { Enum.KeyCode.H }))
		controller:Destroy()
	end)
end
