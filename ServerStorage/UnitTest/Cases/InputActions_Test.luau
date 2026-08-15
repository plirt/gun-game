local StarterPlayer = game:GetService("StarterPlayer")

local InputActions = require(StarterPlayer.StarterPlayerScripts.Client.Main.InputActions)

local function create_consumer(calls)
	local consumer = {
		ready = true,
	}
	function consumer:CanAcceptInput()
		return self.ready
	end
	function consumer:Reload()
		table.insert(calls, "Reload")
		return true
	end
	function consumer:CommandTarget()
		table.insert(calls, "CommandTarget")
		return true
	end
	function consumer:BeginFire()
		table.insert(calls, "BeginFire")
		return true
	end
	function consumer:EndFire()
		table.insert(calls, "EndFire")
	end
	function consumer:BeginAim()
		table.insert(calls, "BeginAim")
		return true
	end
	function consumer:EndAim()
		table.insert(calls, "EndAim")
	end
	return consumer
end

return function(context)
	context.Test("semantic actions route only through the active consumer contract", function()
		local calls = {}
		local consumer = create_consumer(calls)
		local router = InputActions.New(function()
			return consumer
		end, function()
			return true
		end)

		context.expect.Truthy(router:Dispatch("Reload", "Pressed"))
		context.expect.Truthy(router:Dispatch("CommandTarget", "Pressed"))
		context.expect.Truthy(router:Dispatch("Fire", "Pressed"))
		context.expect.Truthy(router:Dispatch("Fire", "Released"))
		context.expect.Truthy(router:Dispatch("Aim", "Pressed"))
		context.expect.Truthy(router:Dispatch("Aim", "Released"))
		context.expect.Equal(table.concat(calls, ","), "Reload,CommandTarget,BeginFire,EndFire,BeginAim,EndAim")
	end)

	context.Test("blocked contexts reject presses but still release held actions", function()
		local calls = {}
		local consumer = create_consumer(calls)
		local context_active = false
		local router = InputActions.New(function()
			return consumer
		end, function()
			return context_active
		end)

		context.expect.Falsy(router:Dispatch("Fire", "Pressed"))
		context.expect.Truthy(router:Dispatch("Fire", "Released"))
		context.expect.Truthy(router:Dispatch("Aim", "Released"))
		context.expect.Equal(table.concat(calls, ","), "EndFire,EndAim")

		context_active = true
		consumer.ready = false
		context.expect.Falsy(router:Dispatch("Reload", "Pressed"))
		context.expect.Equal(#calls, 2)
	end)
end
