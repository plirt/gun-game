local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local hit_feedback_controller = {}

local local_player = Players.LocalPlayer
local gui = nil
local marker = nil
local marker_strokes = {}
local active_manager = nil
local fire_pulse = 0
local hit_pulse = 0
local render_connection

local MARKER_SIZE = 28
local MARKER_THICKNESS = 2
local FIRE_DECAY = 10
local HIT_DECAY = 7

local function create_stroke(parent, rotation)
	local stroke = Instance.new("Frame")
	stroke.AnchorPoint = Vector2.new(0.5, 0.5)
	stroke.Position = UDim2.fromScale(0.5, 0.5)
	stroke.Size = UDim2.fromOffset(MARKER_SIZE, MARKER_THICKNESS)
	stroke.Rotation = rotation
	stroke.BackgroundColor3 = Color3.new(1, 1, 1)
	stroke.BorderSizePixel = 0
	stroke.BackgroundTransparency = 1
	stroke.Parent = parent
	table.insert(marker_strokes, stroke)
	return stroke
end

local function build_gui()
	if gui then
		return
	end
	local player_gui = local_player:WaitForChild("PlayerGui")
	gui = Instance.new("ScreenGui")
	gui.Name = "HitFeedbackGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ScreenInsets = Enum.ScreenInsets.None
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = player_gui
	marker = Instance.new("Frame")
	marker.Name = "Marker"
	marker.AnchorPoint = Vector2.new(0.5, 0.5)
	marker.Position = UDim2.fromScale(0.5, 0.5)
	marker.Size = UDim2.fromOffset(MARKER_SIZE, MARKER_SIZE)
	marker.BackgroundTransparency = 1
	marker.Parent = gui
	create_stroke(marker, 45)
	create_stroke(marker, -45)
end

local function get_marker_position()
	if active_manager and active_manager.laser_dot_screen_position then
		return UDim2.fromOffset(active_manager.laser_dot_screen_position.X, active_manager.laser_dot_screen_position.Y)
	end
	return UDim2.fromScale(0.5, 0.5)
end

local function set_marker(alpha, scale)
	if not marker then
		return
	end
	marker.Position = get_marker_position()
	marker.Size = UDim2.fromOffset(MARKER_SIZE * scale, MARKER_SIZE * scale)
	for _, stroke in marker_strokes do
		stroke.BackgroundTransparency = 1 - alpha
		stroke.Size = UDim2.fromOffset(MARKER_SIZE * scale, MARKER_THICKNESS)
	end
end

local function update_feedback(delta_time)
	fire_pulse = math.max(fire_pulse - delta_time * FIRE_DECAY, 0)
	hit_pulse = math.max(hit_pulse - delta_time * HIT_DECAY, 0)
	local alpha = math.max(hit_pulse, fire_pulse * 0.3)
	local scale = 1 + fire_pulse * 0.35 + hit_pulse * 0.7
	set_marker(alpha, scale)
	if fire_pulse == 0 and hit_pulse == 0 and render_connection then
		render_connection:Disconnect()
		render_connection = nil
	end
end

local function ensure_rendering()
	if render_connection then
		return
	end
	render_connection = RunService.RenderStepped:Connect(update_feedback)
end

function hit_feedback_controller.set_manager(manager)
	active_manager = manager
end

function hit_feedback_controller.pulse_fire(manager)
	active_manager = manager or active_manager
	fire_pulse = 1
	ensure_rendering()
end

function hit_feedback_controller.pulse_hit()
	hit_pulse = 1
	ensure_rendering()
end

function hit_feedback_controller.setup(remotes)
	build_gui()
	local hit_remote = remotes:WaitForChild("WeaponHitConfirm")
	hit_remote.OnClientEvent:Connect(function()
		hit_feedback_controller.pulse_hit()
	end)
end

return hit_feedback_controller
