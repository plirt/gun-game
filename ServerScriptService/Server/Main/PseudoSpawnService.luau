local PseudoSpawnService = {}

local ServerConstants = require(script.Parent.ServerConstants)
local SpawnProtectionService = require(script.Parent.SpawnProtectionService)

local SPAWN_FOLDER_NAME = "PseudoSpawnLocations"
local SPAWN_HEIGHT_OFFSET = 3.5

local random = Random.new()

local function get_spawn_parts()
	local folder = workspace:FindFirstChild(SPAWN_FOLDER_NAME)
	if not folder then
		return {}
	end

	local spawns = {}
	for _, child in folder:GetChildren() do
		if child:IsA("BasePart") then
			table.insert(spawns, child)
		end
	end

	table.sort(spawns, function(a, b)
		return a.Name < b.Name
	end)

	return spawns
end

local function get_character_root(character: Model): BasePart?
	local root = character:FindFirstChild("HumanoidRootPart") or character:WaitForChild("HumanoidRootPart", 5)
	return root and root:IsA("BasePart") and root or nil
end

local function clear_velocity(character: Model)
	for _, descendant in character:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.AssemblyLinearVelocity = Vector3.zero
			descendant.AssemblyAngularVelocity = Vector3.zero
		end
	end
end

function PseudoSpawnService.GetRandomSpawn(): BasePart?
	local spawns = get_spawn_parts()
	if #spawns == 0 then
		return nil
	end
	return spawns[random:NextInteger(1, #spawns)]
end

function PseudoSpawnService.TeleportCharacter(character: Model): boolean
	local spawn_part = PseudoSpawnService.GetRandomSpawn()
	if not spawn_part then
		return false
	end

	local root = get_character_root(character)
	if not root then
		return false
	end

	local target_cframe = spawn_part.CFrame + Vector3.new(0, SPAWN_HEIGHT_OFFSET, 0)
	character:PivotTo(target_cframe)
	clear_velocity(character)
	return true
end

function PseudoSpawnService.TeleportPlayer(player: Player): boolean
	local character = player.Character or player.CharacterAdded:Wait()
	local teleported = PseudoSpawnService.TeleportCharacter(character)
	if teleported then
		SpawnProtectionService.Apply(character, ServerConstants.SPAWN_PROTECTION_SECONDS)
	end
	return teleported
end

function PseudoSpawnService.Setup()
end

return PseudoSpawnService
