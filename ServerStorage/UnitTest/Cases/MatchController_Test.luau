return function(test_context)
	local MatchController = require(game.StarterPlayer.StarterPlayerScripts.Client.Main.MatchController)
	local expect = test_context.expect

	local function create_controller()
		return MatchController.New({}, function() end, function() end)
	end

	-- Match payloads expose a deeply immutable presentation view.
	test_context.Test("match views cannot mutate controller state", function()
		local controller = create_controller()
		controller:Receive({
			match_id = "match-1",
			phase = "active",
			scores = { { user_id = 1, kills = 2, deaths = 0 } },
		})
		local view = controller:GetPayload()
		expect.Throws(function()
			view.phase = "tampered"
		end)
		expect.Throws(function()
			view.scores[1].kills = 999
		end)
		expect.Equal(controller:GetPayload().phase, "active")
		expect.Equal(controller:GetPayload().scores[1].kills, 2)
	end)

	-- Each received payload replaces the view without mutating prior snapshots.
	test_context.Test("new match payloads replace immutable views", function()
		local controller = create_controller()
		controller:Receive({ match_id = "match-1", phase = "intermission" })
		local old_view = controller:GetPayload()
		controller:Receive({ match_id = "match-1", phase = "active" })
		local new_view = controller:GetPayload()
		expect.Falsy(old_view == new_view)
		expect.Equal(old_view.phase, "intermission")
		expect.Equal(new_view.phase, "active")
	end)
end
