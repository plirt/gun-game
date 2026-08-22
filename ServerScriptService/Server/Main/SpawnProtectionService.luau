local Debris = game:GetService("Debris")

local SpawnProtectionService = {}

local FORCE_FIELD_NAME = "SpawnProtection"

function SpawnProtectionService.Apply(character: Model, duration: number): ForceField
	assert(character:IsA("Model"), "spawn protection requires a character model")
	assert(type(duration) == "number" and duration > 0, "spawn protection duration must be positive")
	local existing = character:FindFirstChild(FORCE_FIELD_NAME)
	if existing then
		existing:Destroy()
	end
	local force_field = Instance.new("ForceField")
	force_field.Name = FORCE_FIELD_NAME
	force_field.Visible = true
	force_field.Parent = character
	Debris:AddItem(force_field, duration)
	return force_field
end

function SpawnProtectionService.IsProtected(character: Instance?): boolean
	return character ~= nil and character:FindFirstChildWhichIsA("ForceField") ~= nil
end

return SpawnProtectionService
