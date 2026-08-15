return function(test_context)
	local Main = game.ServerScriptService.Server.Main
	local NpcRegistry = require(Main.Npc.NpcRegistry)
	local NpcValues = require(Main.Npc.NpcValues)
	local expect = test_context.expect

	test_context.Test("registration is idempotent and removal clears ownership", function()
		NpcRegistry.Start()
		local npc = Instance.new("Model")
		NpcValues.WriteBool(npc, "managed_npc", true)
		NpcValues.WriteString(npc, "map_id", "UnitTestMap")
		NpcValues.WriteString(npc, "npc_type", "Terrorist")
		NpcRegistry.Register(npc)
		NpcRegistry.Register(npc)
		expect.Equal(#NpcRegistry.GetByMap("UnitTestMap"), 1)
		expect.Truthy(NpcRegistry.IsEnemy(npc))
		NpcRegistry.Remove(npc)
		expect.Falsy(NpcRegistry.IsManaged(npc))
		expect.Equal(npc.Parent, nil)
	end)
end
