return function(test_context)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local AttachmentEffects = require(ReplicatedStorage.Modules.Shared.AttachmentEffects)
	local GunCatalog = require(ReplicatedStorage.Modules.Shared.GunCatalog)
	local expect = test_context.expect

	test_context.Test("public catalog serialization is cached and complete", function()
		local first = GunCatalog.SerializePublic()
		local second = GunCatalog.SerializePublic()
		expect.Equal(first, second)
		expect.Equal(#first, #GunCatalog.GetAll())
	end)

	test_context.Test("unknown weapons and mismatched attachment slots are rejected", function()
		expect.Equal(GunCatalog.GetWeapon("missing"), nil)
		local result = AttachmentEffects.Apply({ spread_hip = 10 }, { Sight = "VerticalGrip" })
		expect.Equal(result.spread_hip, 10)
	end)
end
