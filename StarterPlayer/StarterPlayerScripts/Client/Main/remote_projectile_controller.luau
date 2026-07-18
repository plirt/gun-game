local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local projectile_handler = require(ReplicatedStorage.Modules.Client.ProjectileHandler)
local visualizer = require(ReplicatedStorage.Modules.Client.ProjectileHandler:WaitForChild("Visualizer"))
local WeaponConfig = require(ReplicatedStorage.Modules.Shared.WeaponConfig)

local remote_projectile_controller = {}
local config_cache = {}

local MAX_NETWORK_BATCH_SIZE = 48
local MAX_DIRECTIONS_PER_SHOT = 4
local MAX_SHOTS_PER_FRAME = 6

type RemoteFolder = Folder & {
	WeaponReplicate: UnreliableRemoteEvent,
}

type Context = {
	player: Player,
	remotes: RemoteFolder,
}

local function get_config(gun_name: string)
	local cached_config = config_cache[gun_name]
	if cached_config then
		return cached_config
	end
	local configs = ReplicatedStorage:WaitForChild("GunConfigs")
	local config_module = configs:FindFirstChild(gun_name)

	if not config_module then
		return nil
	end

	local ok, config = pcall(function()
		return WeaponConfig.normalize(require(config_module))
	end)

	if not ok then
		return nil
	end
	config_cache[gun_name] = config
	return config
end

local function get_character_gun(shooter: Instance)
	if shooter:IsA("Player") then
		local character = shooter.Character
		return character and character:FindFirstChild("EquippedCharacterGun")
	end

	if shooter:IsA("Model") then
		return shooter:FindFirstChild("HeldGun", true) or shooter:FindFirstChild("EquippedCharacterGun", true)
	end
	return nil
end

local function get_muzzle(gun: Instance?)
	if not gun then
		return nil, nil
	end

	local fire_point = gun:FindFirstChild("FirePoint", true)
	if fire_point and fire_point:IsA("Attachment") then
		return fire_point.WorldCFrame, fire_point
	end

	local muzzle = gun:FindFirstChild("Muzzle", true)
	if not muzzle or not muzzle:IsA("BasePart") then
		return gun:GetPivot(), nil
	end
	local attachment = muzzle:FindFirstChild("MuzzleAttachment")
	if not attachment or not attachment:IsA("Attachment") then
		attachment = Instance.new("Attachment")
		attachment.Name = "MuzzleAttachment"
		attachment.Parent = muzzle
	end

	attachment.CFrame = CFrame.new(0, 0, -muzzle.Size.Z * 0.5)
	return attachment.WorldCFrame, attachment
end

local function play_shoot_sound(gun: Instance?)
	local sounds = gun and gun:FindFirstChild("Sounds")
	local sound = sounds and (sounds:FindFirstChild("Shoot") or sounds:FindFirstChild("ShootSound"))
		or (gun and (gun:FindFirstChild("Shoot", true) or gun:FindFirstChild("ShootSound", true)))

	if not sound or not sound:IsA("Sound") then
		return
	end

	local clone = sound:Clone()
	clone.Parent = sound.Parent
	clone:Play()
	clone.Ended:Once(function()
		clone:Destroy()
	end)
end

local function process_shot(ctx: Context, shot)
	local shooter = shot[1]
	local gun_name = shot[2]
	local origin = shot[3]
	local direction_payload = shot[4]
	local play_sound = shot[5]
	if shooter == ctx.player then
		return
	end
	if typeof(shooter) ~= "Instance" or type(gun_name) ~= "string" or typeof(origin) ~= "Vector3" then
		return
	end
	local directions = typeof(direction_payload) == "Vector3" and { direction_payload } or direction_payload
	if type(directions) ~= "table" or #directions == 0 or #directions > MAX_DIRECTIONS_PER_SHOT then
		return
	end
	for _, direction in directions do
		if typeof(direction) ~= "Vector3" or direction.Magnitude <= 0 then
			return
		end
	end

	local config = get_config(gun_name)
	if not config then
		return
	end
	local character_gun = get_character_gun(shooter)
	local muzzle_cframe, muzzle_attachment = get_muzzle(character_gun)
	visualizer:ShowMuzzleFlash(muzzle_attachment, config, muzzle_cframe or CFrame.new(origin))
	if play_sound ~= false then
		play_shoot_sound(character_gun)
	end
	for _, direction in directions do
		projectile_handler.fire(origin, direction.Unit, shooter, config)
	end
end

function remote_projectile_controller.setup(ctx: Context)
	local pending_shots = {}
	local next_shot_index = 1
	ctx.remotes:WaitForChild("WeaponReplicate").OnClientEvent:Connect(function(payload_or_shooter, gun_name, origin, direction_payload, play_sound)
		if type(payload_or_shooter) == "table" then
			if #payload_or_shooter == 0 or #payload_or_shooter > MAX_NETWORK_BATCH_SIZE then
				return
			end
			for _, shot in payload_or_shooter do
				if type(shot) == "table" then
					table.insert(pending_shots, shot)
				end
			end
			return
		end
		table.insert(pending_shots, { payload_or_shooter, gun_name, origin, direction_payload, play_sound })
	end)

	RunService.RenderStepped:Connect(function()
		local processed = 0
		while processed < MAX_SHOTS_PER_FRAME and next_shot_index <= #pending_shots do
			process_shot(ctx, pending_shots[next_shot_index])
			next_shot_index += 1
			processed += 1
		end
		if next_shot_index > #pending_shots then
			table.clear(pending_shots)
			next_shot_index = 1
		elseif next_shot_index > 64 then
			local remaining = {}
			for index = next_shot_index, #pending_shots do
				table.insert(remaining, pending_shots[index])
			end
			pending_shots = remaining
			next_shot_index = 1
		end
	end)
end
return remote_projectile_controller
