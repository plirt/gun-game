local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AttachmentEffects = require(ReplicatedStorage.Modules.Shared.AttachmentEffects)
local AttachmentModifier = require(ReplicatedStorage.Modules.Shared.AttachmentModifier)
local GunAimController = require(ReplicatedStorage.Modules.Client.GunAimController)
local GunAnimationController = require(ReplicatedStorage.Modules.Client.GunAnimationController)
local GunEquipController = require(ReplicatedStorage.Modules.Client.GunEquipController)
local GunFireController = require(ReplicatedStorage.Modules.Client.GunFireController)
local GunFrameController = require(ReplicatedStorage.Modules.Client.GunFrameController)
local GunMotionState = require(ReplicatedStorage.Modules.Client.GunMotionState)
local GunRecoilController = require(ReplicatedStorage.Modules.Client.GunRecoilController)
local GunReloadController = require(ReplicatedStorage.Modules.Client.GunReloadController)
local GunReticleController = require(ReplicatedStorage.Modules.Client.GunReticleController)
local GunStateMachine = require(ReplicatedStorage.Modules.Client.GunStateMachine)
local GunViewmodelBuilder = require(ReplicatedStorage.Modules.Client.GunViewmodelBuilder)
local WeaponConfig = require(ReplicatedStorage.Modules.Shared.WeaponConfig)
local WeaponMath = require(ReplicatedStorage.Modules.Shared.WeaponMath)


local GunManager = {}
GunManager.__index = GunManager

function GunManager.New(gun_name, attachments, options)
	options = options or {}
	local camera = workspace.CurrentCamera
	assert(camera, "GunManager needs workspace.CurrentCamera")

	local viewmodel_template = ReplicatedStorage:WaitForChild("Viewmodel")
	local gun_template = ReplicatedStorage:WaitForChild("Guns"):WaitForChild(gun_name)
	local config_module = ReplicatedStorage:WaitForChild("GunConfigs"):WaitForChild(gun_name)
	local base_config = WeaponConfig.Normalize(require(config_module))

	local viewmodel = viewmodel_template:Clone()
	local gun_model = gun_template:Clone()

	local managed_marker = Instance.new("BoolValue")
	managed_marker.Name = "ManagedByGunManager"
	managed_marker.Value = true
	managed_marker.Parent = viewmodel
	GunViewmodelBuilder.WriteStringValue(viewmodel, "GunName", gun_name)
	gun_model.Name = gun_name
	gun_model.Parent = viewmodel

	local supported_attachments = GunViewmodelBuilder.GetSupportedAttachments(gun_model, attachments)
	local config = AttachmentEffects.Apply(base_config, supported_attachments)

	GunViewmodelBuilder.Weld(viewmodel)
	GunViewmodelBuilder.AttachGun(gun_model, viewmodel.HumanoidRootPart, config)

	local self = setmetatable({}, GunManager)

	self.gun_name = gun_name
	self.render_step_name = "GunManager_" .. gun_name .. "_" .. HttpService:GenerateGUID(false)
	self.viewmodel = viewmodel
	self.gun_model = gun_model
	self.camera = camera
	self.camera_anchor = viewmodel:FindFirstChild("CameraBone") or viewmodel:FindFirstChild("CameraPart")
	local viewmodel_root = viewmodel.HumanoidRootPart
	local right_arm_motor = viewmodel_root:FindFirstChild("Right Arm")
	local left_arm_motor = viewmodel_root:FindFirstChild("Left Arm")
	self.right_arm_motor = right_arm_motor and right_arm_motor:IsA("Motor6D") and right_arm_motor or nil
	self.left_arm_motor = left_arm_motor and left_arm_motor:IsA("Motor6D") and left_arm_motor or nil
	self.right_arm_base_c0 = self.right_arm_motor and self.right_arm_motor.C0 or CFrame.identity
	self.left_arm_base_c0 = self.left_arm_motor and self.left_arm_motor.C0 or CFrame.identity
	self.ads_point = GunViewmodelBuilder.FindAdsPoint(gun_model)
	self.sight_part = GunViewmodelBuilder.FindSightPart(gun_model)
	self.base_config = base_config
	self.config = config
	self.attachments = table.clone(supported_attachments)
	self.movement_state = options.movement_state
	self.record_replay_shot = options.record_replay_shot
	self.random = Random.new()
	self.animation_controller = nil
	self.idle_track = nil
	self.ads_track = nil

	self.equipped = false
	self.equipping = false
	self.unequipping = false
	self.aiming = false
	self.reloading = false
	self.weapon_state = "idle"
	self.last_fire_time = 0
	self.magazine = config.magazine_size
	self.reserve = config.reserve_ammo
	self.spread_heat = 0
	self.aim_alpha = 0
	self.aim_velocity = 0
	self.procedural_time = 0
	self.procedural_move_alpha = 0
	self.camera_move_alpha = 0

	GunMotionState.Reset(self)
	self.last_recoil_time = 0
	self.last_camera_cframe = camera.CFrame

	self.trigger_held = false
	self.fire_loop_running = false
	self.equipping = false
	self.unequipping = false
	self.unequip_started_at = 0
	self.unequip_token = 0
	self.render_bound = false
	self.equip_token = 0
	self.reload_token = 0
	self.fire_animation_token = 0
	self.next_aim_report_time = 0
	self.last_aim_reported = false

	self:PreloadAnimations()
	return self
end

function GunManager:SyncAttachmentEffects()
	self.attachments = GunViewmodelBuilder.GetSupportedAttachments(self.gun_model, self.attachments)
	self.config = AttachmentEffects.Apply(self.base_config, self.attachments)
end

function GunManager:SyncAttachments()
	self:SyncAttachmentEffects()
	AttachmentModifier.ClearAll(self.gun_model)
	AttachmentModifier.ApplyLoadout(self.gun_model, self.attachments)
	self.ads_point = GunViewmodelBuilder.FindAdsPoint(self.gun_model)
	self.sight_part = GunViewmodelBuilder.FindSightPart(self.gun_model)
	GunReticleController.Refresh(self)
	self.ads_alignment_position = nil
end

function GunManager:SetAttachment(attachment_type, attachment_name)
	if not AttachmentModifier.CanAttach(self.gun_model, attachment_name) then
		return false
	end
	self.attachments[attachment_type] = attachment_name
	self:SyncAttachmentEffects()
	if self.equipped then
		self:SyncAttachments()
	end
	return true
end

function GunManager:RemoveAttachment(attachment_type)
	self.attachments[attachment_type] = nil
	self:SyncAttachmentEffects()
	if self.equipped then
		self:SyncAttachments()
	end
end

function GunManager:GetAttachments()
	return table.clone(self.attachments)
end

function GunManager:GetStatus()
	return {
		equipped = self.equipped,
		aiming = self.aiming,
		reloading = self.reloading,
		magazine = self.magazine,
		reserve = self.reserve,
		gun_name = self.gun_name,
	}
end

function GunManager:GetAnimationTrack(animation_name)
	return self.animation_controller and self.animation_controller:GetTrack(animation_name) or nil
end

function GunManager:PlayAnimation(animation_name, fade_time, speed, looped)
	if not self.animation_controller then
		return nil
	end
	return self.animation_controller:Play(animation_name, fade_time, speed, looped)
end

function GunManager:StopAnimation(animation_name, fade_time)
	if self.animation_controller then
		self.animation_controller:Stop(
			animation_name,
			fade_time or self.config.animation_fade_time or 0.12
		)
	end
end

function GunManager:StopAllAnimations(fade_time)
	if self.animation_controller then
		self.animation_controller:StopAll(fade_time)
	end
	self.idle_track = nil
end

function GunManager:ResumeIdle(fade_time)
	if (not self.equipped and not self.unequipping) or not self.animation_controller then
		return nil
	end
	self.idle_track = self.animation_controller:PlayIdle(
		fade_time or self.config.idle_resume_fade_time or self.config.idle_fade_time or 0.15,
		self.config.idle_speed or 1
	)
	return self.idle_track
end

function GunManager:PreloadAnimations()
	local original_parent = self.viewmodel.Parent
	local temporary_parent = nil
	local hidden_parts = nil

	if not self.viewmodel:IsDescendantOf(workspace) then
		temporary_parent = self.camera or workspace.CurrentCamera or workspace
		hidden_parts = {}
		for _, descendant in self.viewmodel:GetDescendants() do
			if descendant:IsA("BasePart") then
				hidden_parts[descendant] = descendant.LocalTransparencyModifier
				descendant.LocalTransparencyModifier = 1
			end
		end
		self.viewmodel.Parent = temporary_parent
	end

	self.animation_controller = GunAnimationController.New(self.viewmodel, self.gun_model)

	if hidden_parts then
		for part, local_transparency in hidden_parts do
			if part.Parent then
				part.LocalTransparencyModifier = local_transparency
			end
		end
	end

	if temporary_parent then
		self.viewmodel.Parent = original_parent
	end
end

function GunManager:IsActionReady()
	return self.equipped and not self.equipping and not self.unequipping and not GunStateMachine.IsBusy(self)
end

function GunManager:CanAcceptInput()
	return self:IsActionReady()
end

function GunManager:BeginFire()
	if not self:CanAcceptInput() then
		return false
	end
	self.trigger_held = true
	if self.fire_loop_running then
		return true
	end
	self.fire_loop_running = true
	task.spawn(function()
		while self.trigger_held and self.equipped and not self.destroyed do
			GunFireController.Fire(self)
			task.wait()
		end
		self.fire_loop_running = false
	end)
	return true
end

function GunManager:EndFire()
	self.trigger_held = false
end

function GunManager:Reload()
	self:EndFire()
	if not self:CanAcceptInput() then
		return false
	end
	GunReloadController.Reload(self)
	return true
end

function GunManager:CommandTarget()
	if not self:CanAcceptInput() then
		return false
	end
	GunAimController.CommandTargetedNpc(self)
	return true
end

function GunManager:BeginAim()
	if not self:CanAcceptInput() then
		return false
	end
	self:SetAiming(true)
	return true
end

function GunManager:EndAim()
	self:SetAiming(false)
end

function GunManager:AddRecoil()
	GunRecoilController.AddRecoil(self)
end

function GunManager:ReportAimState(force)
	GunAimController.Report(self, force)
end

function GunManager:SetAiming(value)
	GunAimController.SetAiming(self, value)
end

function GunManager:Update(delta_time)
	GunFrameController.Update(self, delta_time)
end

local function get_equip_deps()
	return {
		cleanup_camera_viewmodels = GunViewmodelBuilder.CleanupCameraViewmodels,
		set_viewmodel_hidden = GunViewmodelBuilder.SetHidden,
		restore_viewmodel_visibility = GunViewmodelBuilder.RestoreVisibility,
		reset_motion_state = GunMotionState.Reset,
	}
end

function GunManager.CleanupCameraViewmodels(keep_viewmodel)
	GunViewmodelBuilder.CleanupCameraViewmodels(workspace.CurrentCamera, keep_viewmodel)
end

function GunManager:Equip()
	return GunEquipController.Equip(self, get_equip_deps())
end

function GunManager:FinishUnequip()
	GunEquipController.FinishUnequip(self, get_equip_deps())
end

function GunManager:Unequip()
	self:EndFire()
	self:EndAim()
	return GunEquipController.Unequip(self, get_equip_deps())
end

function GunManager:Destroy()
	self:EndFire()
	self:EndAim()
	GunEquipController.Destroy(self)
end
return GunManager
