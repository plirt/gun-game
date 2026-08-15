local RunService = game:GetService("RunService")

local SuppressionController = {}
SuppressionController.__index = SuppressionController

local WeaponSessionModule = require(script.Parent.WeaponSession)
local UiFlowStateModule = require(script.Parent.UiFlowState)
type WeaponSession = WeaponSessionModule.WeaponSession
type UiFlowState = UiFlowStateModule.UiFlowState

local SUPPRESSION_DECAY_SECONDS = 2.2
local SUPPRESSION_EVENT_INTERVAL = 0.06
local CAMERA_SHAKE_MAX_ANGLE = math.rad(0.16)

local function create_indicator(player_gui: PlayerGui)
	local existing = player_gui:FindFirstChild("SuppressionGui")
	if existing then
		existing:Destroy()
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "SuppressionGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 90
	gui.Parent = player_gui
	local label = Instance.new("TextLabel")
	label.Name = "Indicator"
	label.AnchorPoint = Vector2.new(0.5, 0)
	label.Position = UDim2.new(0.5, 0, 0, 58)
	label.Size = UDim2.new(0, 180, 0, 20)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.Text = "SUPPRESSED"
	label.TextColor3 = Color3.fromRGB(210, 210, 210)
	label.TextSize = 11
	label.TextTransparency = 1
	label.Parent = gui
	local bar = Instance.new("Frame")
	bar.Name = "Intensity"
	bar.AnchorPoint = Vector2.new(0.5, 0)
	bar.Position = UDim2.new(0.5, 0, 0, 80)
	bar.Size = UDim2.new(0, 0, 0, 2)
	bar.BackgroundColor3 = Color3.fromRGB(205, 205, 205)
	bar.BackgroundTransparency = 1
	bar.BorderSizePixel = 0
	bar.Parent = gui
	return gui, label, bar
end

function SuppressionController.New(
	player: Player,
	weapon_session: WeaponSession,
	ui_flow: UiFlowState,
	is_replay_active: () -> boolean
)
	return setmetatable({
		player = player,
		weapon_session = weapon_session,
		ui_flow = ui_flow,
		is_replay_active = is_replay_active,
		intensity = 0,
		last_event_time = 0,
		random = Random.new(),
		indicator_gui = nil,
		label = nil,
		bar = nil,
		render_connection = nil,
	}, SuppressionController)
end

function SuppressionController:GetIntensity(): number
	return self.intensity
end

function SuppressionController:Update(delta_time: number)
	self.intensity = math.max(0, self.intensity - delta_time / SUPPRESSION_DECAY_SECONDS)
	local visible_alpha = self.intensity * self.intensity
	self.label.TextTransparency = 1 - visible_alpha * 0.82
	self.bar.Size = UDim2.new(0, 150 * visible_alpha, 0, 2)
	self.bar.BackgroundTransparency = 1 - visible_alpha * 0.7
	if self.intensity == 0 and self.render_connection then
		self.render_connection:Disconnect()
		self.render_connection = nil
	end
end

function SuppressionController:EnsureRendering()
	if self.render_connection then
		return
	end
	self.render_connection = RunService.RenderStepped:Connect(function(delta_time)
		self:Update(delta_time)
	end)
end

function SuppressionController:Apply(strength: number, incoming_direction: Vector3?)
	if self.ui_flow:IsMenuOpen() or self.is_replay_active() or strength <= 0 then
		return
	end
	local now = os.clock()
	if now - self.last_event_time < SUPPRESSION_EVENT_INTERVAL then
		self.intensity = math.max(self.intensity, strength)
		self:EnsureRendering()
		return
	end
	self.last_event_time = now
	self.intensity = math.clamp(math.max(self.intensity, strength * 0.85) + strength * 0.2, 0, 1)
	self:EnsureRendering()
	local manager = self.weapon_session:GetActiveGun()
	if manager and manager.equipped then
		local direction_sign = incoming_direction and math.sign(incoming_direction:Dot(manager.camera.CFrame.RightVector)) or 0
		local pitch = self.random:NextNumber(-CAMERA_SHAKE_MAX_ANGLE, CAMERA_SHAKE_MAX_ANGLE) * strength
		local yaw = (self.random:NextNumber(-0.45, 0.45) - direction_sign * 0.35) * CAMERA_SHAKE_MAX_ANGLE * strength
		local roll = self.random:NextNumber(-0.5, 0.5) * CAMERA_SHAKE_MAX_ANGLE * strength
		manager.screen_shake_rotation += Vector3.new(pitch, yaw, roll)
	end
end

function SuppressionController:Start()
	if self.indicator_gui then
		return
	end
	self.indicator_gui, self.label, self.bar = create_indicator(self.player:WaitForChild("PlayerGui"))
end

function SuppressionController:Destroy()
	if self.render_connection then
		self.render_connection:Disconnect()
		self.render_connection = nil
	end
	if self.indicator_gui then
		self.indicator_gui:Destroy()
		self.indicator_gui = nil
	end
end

return SuppressionController
