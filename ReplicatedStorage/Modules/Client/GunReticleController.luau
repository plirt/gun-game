local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AttachmentModifier = require(ReplicatedStorage.Modules.Shared.AttachmentModifier)
local ReticleData = require(ReplicatedStorage.Data.ReticleData)

local GunReticleController = {}

local CAMERA_FACING_ROTATION = CFrame.Angles(0, math.pi, 0)


local function read_string_value(parent: Instance, name: string): string?
	local value = parent:FindFirstChild(name)
	if value and value:IsA("StringValue") then
		return value.Value
	end
	return nil
end

local function get_reticle_data_key(name: string?): string?
	if not name or name == "" then
		return nil
	end
	if ReticleData[name] then
		return name
	end
	local underscored = name:gsub("(%l)(%u)", "%1_%2")
	if ReticleData[underscored] then
		return underscored
	end
	local compact_name = name:gsub("_", ""):lower()
	for key in ReticleData do
		if key:gsub("_", ""):lower() == compact_name then
			return key
		end
	end
	return nil
end

function GunReticleController.GetSightData(manager)
	local mounted_sight = AttachmentModifier.FindMounted(manager.gun_model, "Sight")
	if mounted_sight then
		local data_key = read_string_value(mounted_sight, "ReticleDataKey")
			or read_string_value(mounted_sight, "AttachmentName")
			or mounted_sight.Name
		local reticle_key = get_reticle_data_key(data_key)
		if reticle_key then
			return ReticleData[reticle_key]
		end
	end
	return manager.config.sight_data
end

function GunReticleController.GetCameraCframe(ads_point: Attachment): CFrame
	return ads_point.WorldCFrame * CAMERA_FACING_ROTATION
end

function GunReticleController.Clear(manager)
	if manager.scope_reticle_gui then
		manager.scope_reticle_gui:Destroy()
	end
	manager.scope_reticle_gui = nil
	manager.scope_reticle_root = nil
	manager.scope_reticle_data = nil
	manager.scope_reticle_glass = nil
end

function GunReticleController.Refresh(manager)
	GunReticleController.Clear(manager)
	local sight = AttachmentModifier.FindMounted(manager.gun_model, "Sight")
	local sight_data = GunReticleController.GetSightData(manager)
	if not sight or not sight_data or not manager.ads_point then
		return
	end
	local glass = sight:FindFirstChild("Glass", true)
	if not glass or not glass:IsA("BasePart") then
		return
	end

	local gui = Instance.new("BillboardGui")
	gui.Name = "ProjectedReticle"
	gui.Adornee = glass
	gui.AlwaysOnTop = false
	gui.Brightness = 2
	gui.LightInfluence = 0
	gui.MaxDistance = 1000
	gui.Size = UDim2.fromScale(
		math.max(glass.Size.X * (sight_data.aperture_scale or 0.75), 0.12),
		math.max(glass.Size.Y * (sight_data.aperture_scale or 0.75), 0.12)
	)
	gui.Parent = glass

	local aperture = Instance.new("Frame")
	aperture.Name = "Aperture"
	aperture.BackgroundTransparency = 1
	aperture.ClipsDescendants = true
	aperture.Size = UDim2.fromScale(1, 1)
	aperture.Parent = gui
	local aperture_corner = Instance.new("UICorner")
	aperture_corner.CornerRadius = UDim.new(sight_data.style == "acog" and 1 or 0.2, 0)
	aperture_corner.Parent = aperture

	local reticle = Instance.new("CanvasGroup")
	reticle.Name = "Reticle"
	reticle.AnchorPoint = Vector2.new(0.5, 0.5)
	reticle.BackgroundTransparency = 1
	reticle.GroupTransparency = 1
	reticle.Position = UDim2.fromScale(0.5, 0.5)
	reticle.Size = UDim2.fromScale(1, 1)
	reticle.Parent = aperture
	local image = Instance.new("ImageLabel")
	image.Name = "Icon"
	image.AnchorPoint = Vector2.new(0.5, 0.5)
	image.BackgroundTransparency = 1
	image.Image = sight_data.Icon or ""
	image.Position = UDim2.fromScale(0.5, 0.5)
	image.ScaleType = Enum.ScaleType.Fit
	local image_scale = math.clamp(tonumber(sight_data.size) or 1, 0.05, 2)
	image.Size = UDim2.fromScale(image_scale, image_scale)
	image.Parent = reticle

	manager.scope_reticle_gui = gui
	manager.scope_reticle_root = reticle
	manager.scope_reticle_data = sight_data
	manager.scope_reticle_glass = glass
end

local function intersect_glass(camera_cframe: CFrame, glass: BasePart, aperture_scale: number)
	local origin = camera_cframe.Position
	local direction = camera_cframe.LookVector
	local normal = glass.CFrame.LookVector
	local denominator = direction:Dot(normal)
	if math.abs(denominator) < 0.001 then
		return nil
	end
	local distance = (glass.Position - origin):Dot(normal) / denominator
	if distance <= 0 then
		return nil
	end
	local local_hit = glass.CFrame:PointToObjectSpace(origin + direction * distance)
	local half_width = math.max(glass.Size.X * 0.5 * aperture_scale, 0.001)
	local half_height = math.max(glass.Size.Y * 0.5 * aperture_scale, 0.001)
	if math.abs(local_hit.X) > half_width or math.abs(local_hit.Y) > half_height then
		return nil
	end
	return Vector2.new(local_hit.X / half_width, -local_hit.Y / half_height)
end

function GunReticleController.Update(manager, aim_alpha)
	local gui = manager.scope_reticle_gui
	local reticle = manager.scope_reticle_root
	local glass = manager.scope_reticle_glass
	if not gui or not reticle or not glass or not glass.Parent or not manager.camera then
		return
	end
	local sight_data = manager.scope_reticle_data or {}
	local hit = intersect_glass(manager.camera.CFrame, glass, sight_data.aperture_scale or 0.75)
	gui.Enabled = hit ~= nil
	if not hit then
		reticle.GroupTransparency = 1
		return
	end

	local visibility = 0.72 + math.clamp(aim_alpha, 0, 1) * 0.28
	local scale = sight_data.parallax_scale or 1
	local max_shift = sight_data.max_parallax or 0.25
	local shift_x = math.clamp(hit.X * max_shift * scale, -max_shift, max_shift)
	local shift_y = math.clamp(hit.Y * max_shift * scale, -max_shift, max_shift)
	reticle.Position = UDim2.fromScale(0.5 + shift_x, 0.5 + shift_y)
	reticle.GroupTransparency = 1 - visibility
end


return GunReticleController
