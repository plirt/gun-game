return function(test_context)
	local StateStore = require(game.ReplicatedStorage.Modules.Shared.Framework.StateStore)
	local expect = test_context.expect

	test_context.Test("scope reads and writes only declared state", function()
		local store = StateStore.New({ count = 1 }, { "count" })
		local facade = StateStore.BindFacade(store, { Increment = function() end })
		local scope = StateStore.BindScope(store, facade, "Counter", { "count", "Increment" })
		expect.Equal(scope.count, 1)
		scope.count = 2
		expect.Equal(store:Get("count"), 2)
		expect.Truthy(scope.Increment)
	end)

	test_context.Test("scope rejects undeclared reads and writes", function()
		local store = StateStore.New({ owned = true }, { "owned", "secret" })
		local facade = StateStore.BindFacade(store, { PublicAction = function() end })
		local scope = StateStore.BindScope(store, facade, "NarrowScope", { "owned", "PublicAction" })
		expect.Throws(function()
			return scope.secret
		end)
		expect.Throws(function()
			scope.OtherAction = function() end
		end)
	end)

	test_context.Test("subscribers observe one meaningful transition", function()
		local store = StateStore.New({ value = 10 }, { "value" })
		local calls = 0
		local disconnect = store:Subscribe("value", function(current, previous)
			calls += 1
			expect.Equal(previous, 10)
			expect.Equal(current, 11)
		end)
		store:Set("value", 10)
		store:Set("value", 11)
		disconnect()
		store:Set("value", 12)
		expect.Equal(calls, 1)
	end)
end
