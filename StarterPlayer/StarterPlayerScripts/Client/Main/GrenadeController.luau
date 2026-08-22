local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local UtilityViewmodelMotion = require(ReplicatedStorage.Modules.Client.UtilityViewmodelMotion)
local MovementControllerModule = require(script.Parent.MovementController)
local WeaponSessionModule = require(script.Parent.WeaponSession)

type MovementState = MovementControllerModule.MovementState
type WeaponSession = WeaponSessionModule.WeaponSession
type UiFlowPolicy = {
	CanAcceptWeaponInput: (UiFlowPolicy) -> boolean,
}
export type Dependencies = {
	player: Player,
	grenade_equip_remote: RemoteEvent,
	grenade_throw_remote: RemoteEvent,
	grenade_throw_result_remote: RemoteEvent,
	grenade_explode_remote: RemoteEvent,
	run_service: typeof(RunService),
	ui_flow: UiFlowPolicy,
	weapon_session: WeaponSession,
	is_ragdolled: () -> boolean,
	get_movement_state: () -> MovementState,
	set_status: (string) -> (),
	equip_default: () -> boolean,
	sync_mouse: () -> (),
	render: () -> (),
}
export type GrenadeState = {
	animation_track: AnimationTrack?,
	held_model: Model?,
	motion_state: unknown?,
	previous_camera_type: Enum.CameraType?,
	throw_pending: boolean,
	last_throw_at: number,
	throw_request_id: number,
	local_ready_at: number,
	shake_strength: number,
	shake_ends_at: number,
	shake_duration: number,
}

local GrenadeController = {}

local LOCAL_COOLDOWN = 0.35
local REPLENISH_SECONDS = 1.5
local READY_ATTRIBUTE = "grenade_ready_at"
local SHAKE_BINDING_NAME = "GrenadeCameraShake"

local function get_camera_distance(position)
	local camera = workspace.CurrentCamera
	if not camera then
		return math.huge
	end
	return (camera.CFrame.Position - position).Magnitude
end

local function get_occlusion_multiplier(dependencies, position)
	local camera = workspace.CurrentCamera
	local character = dependencies.player.Character
	if not camera then
		return 0
	end
	local offset = position - camera.CFrame.Position
	if offset.Magnitude <= 0.1 then
		return 1
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = character and { character } or {}
	params.IgnoreWater = true
	local result = workspace:Raycast(camera.CFrame.Position, offset, params)
	return result and 0.45 or 1
end

local function add_shake(dependencies: Dependencies, state: GrenadeState, position, maximum_distance)
	local distance = get_camera_distance(position)
	if distance >= maximum_distance then
		return
	end
	local distance_alpha = 1 - math.clamp(distance / maximum_distance, 0, 1)
	local strength = distance_alpha * distance_alpha * get_occlusion_multiplier(dependencies, position)
	state.shake_strength = math.clamp(state.shake_strength + strength, 0, 1)
	state.shake_duration = math.max(state.shake_duration, 0.55 + strength * 0.9)
	state.shake_ends_at = os.clock() + state.shake_duration
end

local function update_shake(state: GrenadeState)
	if state.shake_strength <= 0 then
		return
	end
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local remaining = state.shake_ends_at - os.clock()
	if remaining <= 0 then
		state.shake_strength = 0
		state.shake_duration = 0
		return
	end
	local alpha = math.clamp(remaining / math.max(state.shake_duration, 0.01), 0, 1)
	local envelope = alpha * alpha * state.shake_strength
	local time = os.clock()
	local pitch = math.noise(time * 23, 0, 0) * math.rad(2.8) * envelope
	local yaw = math.noise(0, time * 19, 0) * math.rad(2.2) * envelope
	local roll = math.noise(0, 0, time * 17) * math.rad(1.6) * envelope
	local x = math.noise(time * 15, 4, 0) * 0.12 * envelope
	local y = math.noise(7, time * 16, 0) * 0.1 * envelope
	camera.CFrame *= CFrame.new(x, y, 0) * CFrame.Angles(pitch, yaw, roll)
end

local function destroy_held_model(dependencies, state)
	local animation_track = state.animation_track
	if animation_track then
		animation_track:Stop(0.1)
	end
	state.animation_track = nil
	local held_model = state.held_model
	if held_model and held_model.Parent then
		held_model:Destroy()
	end
	state.held_model = nil
	state.motion_state = nil
	local camera = workspace.CurrentCamera
	if camera and state.previous_camera_type then
		camera.CameraType = state.previous_camera_type
	end
	state.previous_camera_type = nil
end

local function get_ready_at(dependencies: Dependencies, state: GrenadeState)
	local replicated_ready_at = dependencies.player:GetAttribute(READY_ATTRIBUTE)
	if type(replicated_ready_at) ~= "number" then
		replicated_ready_at = 0
	end
	return math.max(state.local_ready_at, replicated_ready_at)
end

local function create_held_model(dependencies, state)
	local viewmodel_template = ReplicatedStorage:FindFirstChild("Viewmodel")
	local utility_items = ReplicatedStorage:FindFirstChild("UtilityItems")
	local grenade_template = utility_items and utility_items:FindFirstChild("Grenade")
	if not viewmodel_template or not viewmodel_template:IsA("Model") or not grenade_template or not grenade_template:IsA("Model") then
		return nil
	end
	local held_model = viewmodel_template:Clone()
	held_model.Name = "GrenadeViewmodel"
	held_model:SetAttribute("utility_viewmodel", true)
	local root = held_model:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		held_model:Destroy()
		return nil
	end
	held_model.PrimaryPart = root
	for _, descendant in held_model:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = descendant == root
			descendant.CanCollide = false
			descendant.CanTouch = false
			descendant.CanQuery = false
			descendant.CastShadow = false
			descendant.Massless = descendant ~= root
		end
	end
	local grenade = grenade_template:Clone()
	grenade.Name = "Grenade"
	local grenade_main = grenade:FindFirstChild("Grenade")
	if not grenade_main or not grenade_main:IsA("BasePart") then
		held_model:Destroy()
		return nil
	end
	grenade.PrimaryPart = grenade_main
	for _, descendant in grenade:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = false
			descendant.CanCollide = false
			descendant.CanTouch = false
			descendant.CanQuery = false
			descendant.CastShadow = false
			descendant.Massless = true
		end
	end
	grenade.Parent = held_model
	grenade:PivotTo(root.CFrame)
	local grip = Instance.new("Motor6D")
	grip.Name = "Grenade"
	grip.Part0 = root
	grip.Part1 = grenade_main
	grip.C0 = CFrame.Angles(0, math.rad(90), 0)
	grip.Parent = root
	local camera = workspace.CurrentCamera
	if not camera then
		held_model:Destroy()
		return nil
	end
	state.previous_camera_type = camera.CameraType == Enum.CameraType.Scriptable
		and Enum.CameraType.Custom
		or camera.CameraType
	camera.CameraType = Enum.CameraType.Scriptable
	held_model.Parent = camera
	local animation_controller = held_model:FindFirstChildWhichIsA("AnimationController")
	local idle_animation = grenade:FindFirstChild("Idle", true)
	if animation_controller and idle_animation and idle_animation:IsA("Animation") then
		local animator = animation_controller:FindFirstChildWhichIsA("Animator") or Instance.new("Animator")
		animator.Parent = animation_controller
		local animation_track = animator:LoadAnimation(idle_animation)
		animation_track.Priority = Enum.AnimationPriority.Action4
		animation_track.Looped = true
		animation_track:Play(0.15)
		state.animation_track = animation_track
	end
	state.motion_state = UtilityViewmodelMotion.New(dependencies.get_movement_state(), workspace.CurrentCamera)
	return held_model
end

local function update_held_model(dependencies, state, delta_time)
	local held_model = state.held_model
	local motion_state = state.motion_state
	local camera = workspace.CurrentCamera
	if not held_model or not held_model.Parent or not motion_state or not camera then
		return
	end
	local viewmodel_camera_cframe, motion = UtilityViewmodelMotion.Update(
		motion_state,
		dependencies.get_movement_state(),
		camera,
		delta_time
	)
	held_model:PivotTo(viewmodel_camera_cframe * motion)
end

function GrenadeController.New(dependencies: Dependencies)
	local controller = {}
	local state = {
		animation_track = nil,
		held_model = nil,
		motion_state = nil,
		previous_camera_type = nil,
		throw_pending = false,
		last_throw_at = 0,
		throw_request_id = 0,
		local_ready_at = 0,
		shake_strength = 0,
		shake_ends_at = 0,
		shake_duration = 0,
	} :: GrenadeState
	local equip_remote = dependencies.grenade_equip_remote
	local throw_remote = dependencies.grenade_throw_remote
	local throw_result_remote = dependencies.grenade_throw_result_remote
	local explode_remote = dependencies.grenade_explode_remote

	function controller:Equip(slot)
		if dependencies.is_ragdolled() then
			dependencies.weapon_session:SetPendingUtility(nil)
			dependencies.weapon_session:SetPendingUtilityUse(false)
			dependencies.set_status("Cannot equip while ragdolled.")
			dependencies.render()
			return false
		end
		local remaining = get_ready_at(dependencies, state) - workspace:GetServerTimeNow()
		if remaining > 0 then
			dependencies.weapon_session:SetPendingUtility(nil)
			dependencies.weapon_session:SetPendingUtilityUse(false)
			dependencies.set_status(string.format("Grenade replenishing: %ds", math.ceil(remaining)))
			dependencies.render()
			return false
		end
		if dependencies.weapon_session:GetActiveUtilityId() == "GRENADE" and state.held_model then
			return true
		end
		destroy_held_model(dependencies, state)
		local held_model = create_held_model(dependencies, state)
		if not held_model then
			return false
		end
		state.held_model = held_model
		dependencies.weapon_session:SetUtility(slot, "GRENADE")
		dependencies.sync_mouse()
		equip_remote:FireServer(true)
		dependencies.weapon_session:SetPendingUtility(nil)
		local use_when_ready = dependencies.weapon_session:ConsumePendingUtilityUse()
		dependencies.weapon_session:SetPendingUtilityUse(false)
		if use_when_ready then
			task.defer(function()
				controller:Use()
			end)
		end
		dependencies.render()
		return true
	end

	function controller:Unequip()
		state.throw_request_id += 1
		state.throw_pending = false
		if not dependencies.weapon_session:GetActiveUtilityId() and not state.held_model then
			return
		end
		destroy_held_model(dependencies, state)
		dependencies.weapon_session:ClearUtility()
		dependencies.sync_mouse()
		equip_remote:FireServer(false)
		dependencies.render()
	end

	function controller:Throw()
		if dependencies.is_ragdolled() then
			return false
		end
		if dependencies.weapon_session:GetActiveUtilityId() ~= "GRENADE" or not state.held_model then
			return false
		end
		if not dependencies.ui_flow:CanAcceptWeaponInput() then
			return false
		end
		local camera = workspace.CurrentCamera
		local now = os.clock()
		if not camera or state.throw_pending or now - state.last_throw_at < LOCAL_COOLDOWN then
			return false
		end
		state.throw_request_id += 1
		local request_id = state.throw_request_id
		state.throw_pending = true
		throw_remote:FireServer(request_id, camera.CFrame.LookVector)
		task.delay(1.5, function()
			if state.throw_request_id == request_id then
				state.throw_pending = false
			end
		end)
		return true
	end

	function controller:Use()
		return self:Throw()
	end

	local throw_result_connection = throw_result_remote.OnClientEvent:Connect(function(request_id, success, ready_at, reason)
		if request_id ~= state.throw_request_id then
			return
		end
		state.throw_pending = false
		if success ~= true then
			dependencies.set_status(reason == "replenishing" and "Grenade replenishing." or "Grenade throw rejected.")
			dependencies.render()
			return
		end
		state.last_throw_at = os.clock()
		state.local_ready_at = type(ready_at) == "number" and ready_at or workspace:GetServerTimeNow() + REPLENISH_SECONDS
		destroy_held_model(dependencies, state)
		dependencies.weapon_session:ClearUtility()
		dependencies.sync_mouse()
		dependencies.set_status("Grenade thrown.")
		dependencies.render()
		task.defer(dependencies.equip_default)
	end)

	local explode_connection = explode_remote.OnClientEvent:Connect(function(position, maximum_distance)
		if typeof(position) == "Vector3" and type(maximum_distance) == "number" then
			add_shake(dependencies, state, position, maximum_distance)
		end
	end)

	dependencies.run_service:BindToRenderStep(SHAKE_BINDING_NAME, Enum.RenderPriority.Camera.Value + 2, function(delta_time)
		update_held_model(dependencies, state, delta_time)
		update_shake(state)
	end)
	function controller:IsThrowPending(): boolean
		return state.throw_pending
	end

	function controller:Destroy()
		state.throw_request_id += 1
		destroy_held_model(dependencies, state)
		dependencies.run_service:UnbindFromRenderStep(SHAKE_BINDING_NAME)
		throw_result_connection:Disconnect()
		explode_connection:Disconnect()
	end

	return controller
end

return GrenadeController
