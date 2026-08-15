return function(test_context)
	local EconomyService = require(game.ServerScriptService.Server.Main.EconomyService)
	local expect = test_context.expect

	local function make_economy(starting_balance)
		local balance = starting_balance
		local mutations = 0
		local publications = 0
		local economy = EconomyService.New({
			GetBalance = function()
				return balance
			end,
			ApplyCashDelta = function(_, amount)
				local previous_balance = balance
				balance = math.max(0, balance + amount)
				mutations += 1
				return { success = true, previous_balance = previous_balance, current_balance = balance }
			end,
		}, function()
			publications += 1
		end)
		return economy, function()
			return balance, mutations, publications
		end
	end

	test_context.Test("successful spend is one atomic mutation", function()
		local economy, observe = make_economy(100)
		local result = economy:TrySpendCash(nil, 40, "Purchase")
		local balance, mutations, publications = observe()
		expect.Truthy(result.success)
		expect.Equal(balance, 60)
		expect.Equal(mutations, 1)
		expect.Equal(publications, 1)
	end)

	test_context.Test("insufficient and malformed spends do not mutate", function()
		local economy, observe = make_economy(25)
		expect.Falsy(economy:TrySpendCash(nil, 26, "Purchase").success)
		expect.Falsy(economy:TrySpendCash(nil, 0, "Purchase").success)
		expect.Falsy(economy:TrySpendCash(nil, 0 / 0, "Purchase").success)
		local balance, mutations, publications = observe()
		expect.Equal(balance, 25)
		expect.Equal(mutations, 0)
		expect.Equal(publications, 0)
	end)
end
