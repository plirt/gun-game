local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GrenadeEffects = {}
GrenadeEffects.__index = GrenadeEffects

local SHAKE_RADIUS = 90
local EXPLOSION_LIGHT_DURATION = 0.14

function GrenadeEffects.New(players, explode_remote)
	return setmetatable({
		players = players,
		explode_remote = explode_remote,
	}, GrenadeEffects)
end

function GrenadeEffects:Emit(position, grenade)
	local holder = Instance.new("Part")
	holder.Name = "GrenadeExplosion"
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.CastShadow = false
	holder.Transparency = 1
	holder.Size = Vector3.one
	holder.Position = position
	holder.Parent = workspace

	local source_sound = grenade:FindFirstChild("Explosion", true)
	if source_sound and source_sound:IsA("Sound") then
		local sound = source_sound:Clone()
		sound.Parent = holder
		sound:Play()
	end
	local vfx_folder = ReplicatedStorage:FindFirstChild("VFX")
	local template = vfx_folder and vfx_folder:FindFirstChild("Explosion")
	if template and template:IsA("Attachment") then
		local attachment = template:Clone()
		attachment.Parent = holder
		for _, descendant in attachment:GetDescendants() do
			if descendant:IsA("ParticleEmitter") then
				local emit_count = descendant:GetAttribute("EmitCount")
				local emit_delay = descendant:GetAttribute("EmitDelay")
				task.delay(type(emit_delay) == "number" and emit_delay or 0, function()
					if descendant.Parent then
						descendant:Emit(type(emit_count) == "number" and math.max(1, math.floor(emit_count)) or 5)
					end
				end)
			elseif descendant:IsA("Light") then
				descendant.Enabled = true
				task.delay(EXPLOSION_LIGHT_DURATION, function()
					if descendant.Parent then
						descendant.Enabled = false
					end
				end)
			end
		end
	end
	for _, player in self.players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") and (root.Position - position).Magnitude <= SHAKE_RADIUS then
			self.explode_remote:FireClient(player, position, SHAKE_RADIUS)
		end
	end
	Debris:AddItem(holder, 8)
end

return GrenadeEffects
