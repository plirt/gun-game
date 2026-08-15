local CollectionService = game:GetService("CollectionService")

local NpcCollection = {}

local MANAGED_NPC_TAG = "ManagedNpc"

function NpcCollection.Register(npc: Model)
	CollectionService:AddTag(npc, MANAGED_NPC_TAG)
end

function NpcCollection.Unregister(npc: Model)
	CollectionService:RemoveTag(npc, MANAGED_NPC_TAG)
end

function NpcCollection.GetReplicated(): { Model }
	local result = {}
	for _, instance in CollectionService:GetTagged(MANAGED_NPC_TAG) do
		if instance:IsA("Model") then
			table.insert(result, instance)
		end
	end
	return result
end

return NpcCollection
