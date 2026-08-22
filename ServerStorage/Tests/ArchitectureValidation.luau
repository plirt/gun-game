local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local StarterPlayer = game:GetService("StarterPlayer")

local Main = ServerScriptService.Server.Main
local ClientMain = StarterPlayer.StarterPlayerScripts.Client.Main
local ReticleData = require(ReplicatedStorage.Data.ReticleData)
local AttachmentCatalog = require(ReplicatedStorage.Modules.Shared.AttachmentCatalog)
local AttachmentEffects = require(ReplicatedStorage.Modules.Shared.AttachmentEffects)
local GunCatalog = require(ReplicatedStorage.Modules.Shared.GunCatalog)
local EconomyService = require(Main.EconomyService)
local NpcRegistry = require(Main.Npc.NpcRegistry)
local NpcValues = require(Main.Npc.NpcValues)
local PlayerState = require(Main.PlayerState)

local ArchitectureValidation = {}

local function expect(condition: boolean, message: string)
	assert(condition, message)
end

local function test_economy()
	local balance = 100
	local mutation_count = 0
	local publications = {}
	local economy = EconomyService.New({
		GetBalance = function()
			return balance
		end,
		ApplyCashDelta = function(_, amount)
			local previous_balance = balance
			balance = math.max(0, balance + amount)
			mutation_count += 1
			return {
				success = true,
				previous_balance = previous_balance,
				current_balance = balance,
			}
		end,
	}, function(_, reason, amount, current_balance)
		table.insert(publications, { reason = reason, amount = amount, balance = current_balance })
	end)

	local added = economy:AddCash(nil, 25, "test_reward")
	expect(added.success and balance == 125, "AddCash must apply the full transaction")
	local invalid = economy:AddCash(nil, 0, "invalid")
	expect(not invalid.success and mutation_count == 1, "invalid rewards must not mutate the profile")
	local insufficient = economy:TrySpendCash(nil, 200, "purchase")
	expect(not insufficient.success and balance == 125, "failed spend must be atomic")
	local spent = economy:TrySpendCash(nil, 40, "purchase")
	expect(spent.success and balance == 85, "TrySpendCash must debit an affordable purchase")
	expect(#publications == 2, "only successful transactions should publish balances")
end

local function test_catalog_and_attachments()
	local public_catalog = GunCatalog.SerializePublic()
	expect(public_catalog == GunCatalog.SerializePublic(), "immutable catalog serialization should be cached")
	expect(GunCatalog.GetWeapon("missing") == nil, "unknown catalog IDs must be rejected")
	expect(#public_catalog == #GunCatalog.GetAll(), "public catalog must represent every definition")

	local base_config = { spread_hip = 10 }
	local invalid = AttachmentEffects.Apply(base_config, { Sight = "VerticalGrip" })
	expect(invalid.spread_hip == 10, "attachment effects must enforce canonical slots")
	local valid = AttachmentEffects.Apply(base_config, { Grip = "VerticalGrip" })
	expect(valid.spread_hip == 9, "valid attachment effects must remain authoritative")
	local holographic = AttachmentCatalog.DescribeAttachment({
		name = "HolographicA",
		display_name = "Holographic A",
		type = "Sight",
	})
	expect(holographic.icon == ReticleData["Holographic_A"].Icon, "sight icons must come from ReticleData")
end

local function test_npc_registry()
	NpcRegistry.Start()
	local npc = Instance.new("Model")
	NpcValues.WriteBool(npc, "managed_npc", true)
	NpcValues.WriteString(npc, "map_id", "ValidationMap")
	NpcValues.WriteString(npc, "npc_id", "validation_npc")
	NpcValues.WriteString(npc, "npc_type", "Terrorist")
	NpcRegistry.Register(npc)
	NpcRegistry.Register(npc)
	expect(NpcRegistry.IsManaged(npc), "registered NPC must be queryable")
	expect(#NpcRegistry.GetByMap("ValidationMap") == 1, "duplicate registration must not duplicate indexes")
	expect(NpcRegistry.IsEnemy(npc), "registry must own threat classification metadata")
	NpcRegistry.SetTeam(npc, "white")
	expect(NpcValues.ReadString(npc, "team_id", "") == "white", "team assignment must update the engine adapter")
	NpcRegistry.Remove(npc)
	expect(not NpcRegistry.IsManaged(npc) and npc.Parent == nil, "removal must invalidate membership and destroy the NPC")
end

local function test_architecture_boundaries()
	expect(
		ReplicatedStorage.Modules.Shared.Framework:FindFirstChild("RuntimeGraph") == nil,
		"runtime service locators must not be present"
	)
	expect(PlayerState.profile == nil, "profile storage must remain private")
	expect(PlayerState.ensure_player_state == nil, "internal profile loaders must not be public")
	expect(PlayerState.mark_dirty == nil, "dirty tracking must remain inside PlayerState")
	expect(PlayerState.sync_cash == nil, "balance publication must remain inside the state/economy boundary")
	expect(PlayerState.GrantItem == nil, "generic inventory mutation must not be public")
	expect(PlayerState.UpdateLoadout == nil, "generic loadout mutation must not be public")
	expect(PlayerState.PlaceBackpackItem == nil, "generic backpack mutation must not be public")
	expect(PlayerState.RemoveBackpackItem == nil, "generic backpack mutation must not be public")
	expect(PlayerState.SetAttachment == nil, "generic attachment mutation must not be public")
	expect(type(PlayerState.AssignLoadout) == "function", "loadout changes must use the invariant-checking domain API")
	expect(type(PlayerState.PackOwnedItem) == "function", "backpack changes must use the invariant-checking domain API")
	expect(type(PlayerState.ConfigureOwnedAttachment) == "function", "attachment changes must use the invariant-checking domain API")

	local vendor_root = ClientMain:FindFirstChild("Vide")
	for _, module in ClientMain:GetDescendants() do
		if not module:IsA("ModuleScript") or vendor_root and module:IsDescendantOf(vendor_root) then
			continue
		end
		for _, forbidden in {
			"BindFacade",
			"BindScope",
			"mutable_state_keys",
			"local application",
			"bind_scope",
			"self: unknown",
		} do
			expect(
				not string.find(module.Source, forbidden, 1, true),
				module:GetFullName() .. " must not use " .. forbidden
			)
		end
	end
	expect(ClientMain:FindFirstChild("UiFlowState") ~= nil, "UI flow must have a focused state owner")
	expect(ClientMain:FindFirstChild("WeaponSession") ~= nil, "weapon lifecycle must have a focused state owner")
	expect(ClientMain:FindFirstChild("ShopState") ~= nil, "shop presentation state must have a focused owner")
	expect(
		ReplicatedStorage.Modules.Shared.Framework:FindFirstChild("StateStore") == nil,
		"unused generic application state store must be removed"
	)
end

function ArchitectureValidation.Run()
	test_economy()
	test_catalog_and_attachments()
	test_npc_registry()
	test_architecture_boundaries()
	return true
end

return ArchitectureValidation
