local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Framework = ReplicatedStorage.Modules.Shared.Framework
local NetworkProtocol = require(Framework.NetworkProtocol)
local StateStore = require(Framework.StateStore)

local GunManager = require(ReplicatedStorage.Modules.Client.GunManager)
local AttachmentModifier = require(ReplicatedStorage.Modules.Shared.AttachmentModifier)
local LoadoutSlots = require(ReplicatedStorage.Modules.Shared.LoadoutSlots)

local Main = {}

local function enable_ignore_gui_inset(instance)
	if instance:IsA("ScreenGui") then
		instance.IgnoreGuiInset = true
	end
end

function Main.Start()
	local player = Players.LocalPlayer
	local player_gui = player:WaitForChild("PlayerGui")
	for _, child in player_gui:GetChildren() do
		enable_ignore_gui_inset(child)
	end
	player_gui.ChildAdded:Connect(enable_ignore_gui_inset)
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local remote_map = NetworkProtocol.WaitForClient(remotes)

	local StateController = require(script.StateController)
	local MouseController = require(script.MouseController)
	local LoadoutController = require(script.LoadoutController)
	local DeathReplayController = require(script.DeathReplayController)
	local DragController = require(script.DragController)
	local GrenadeController = require(script.GrenadeController)
	local Ui = require(script.Ui)
	local UiStateMachine = require(script.UiStateMachine)
	local InputController = require(script.InputController)
	local InputActions = require(script.InputActions)
	local MovementController = require(script.MovementController)
	local FootstepController = require(script.FootstepController)
	local MatchController = require(script.MatchController)
	local HvtController = require(script.HvtController)
	local SuppressionController = require(script.SuppressionController)
	local RemoteProjectileController = require(script.RemoteProjectileController)
	local RagdollController = require(script.RagdollController)
	local HitFeedbackController = require(ReplicatedStorage.Modules.Client.HitFeedbackController)

	local gui = Instance.new("ScreenGui")
	gui.Name = "GunShopGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.SafeAreaCompatibility = Enum.SafeAreaCompatibility.None
	gui.ClipToDeviceSafeArea = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = player_gui

	local application = {
		CELL_SIZE = 44,
		CELL_GAP = 2,
		GRID_COLUMNS = 7,
		GRID_ROWS = 7,
		Players = Players,
		ReplicatedStorage = ReplicatedStorage,
		RunService = RunService,
		UserInputService = UserInputService,
		gun_manager = GunManager,
		attachment_modifier = AttachmentModifier,
		remotes = remotes,
		remote_map = remote_map,
		network_protocol = NetworkProtocol,
		player = player,
		gui = gui,
		default_mouse_icon_enabled = UserInputService.MouseIconEnabled,
		default_mouse_behavior = UserInputService.MouseBehavior,
		managers = {},
		weapon_attachments = {},
		shop_state = nil,
		state_received_at = os.time(),
		status_message = "",
		menu_open = true,
		menu_unlocked_by_death = true,
		ui_flow_state = "first_join",
		death_fade_alpha = 0,
		respawn_menu_pending = false,
		has_spawned_once = false,
		auto_equipped = false,
		menu_view = nil,
		shop_open = false,
		attachments_open = false,
		equipped = false,
		active_slot = nil,
		active_gun_id = nil,
		active_gun = nil,
		pending_utility_slot = nil,
		pending_utility_use = false,
		grenade_throw_pending = false,
		ragdolled = false,
		replay_capture_pending = false,
		replay_active = false,
		selected_attachment_gun_id = nil,
		selected_attachment_type = nil,
		dragging = nil,
		drag_ghost = nil,
		mouse_unlocked = false,
	}

	local mutable_state_keys = {
		"GRID_COLUMNS", "GRID_ROWS", "default_mouse_icon_enabled", "default_mouse_behavior",
		"managers", "weapon_attachments", "shop_state", "state_received_at", "status_message",
		"menu_open", "menu_unlocked_by_death", "ui_flow_state", "death_fade_alpha",
		"respawn_menu_pending", "has_spawned_once", "auto_equipped", "menu_view",
		"shop_open", "attachments_open", "equipped",
		"active_slot", "active_gun_id", "active_gun", "active_utility_id",
		"pending_utility_slot", "pending_utility_use", "grenade_throw_pending", "ragdolled",
		"replay_capture_pending", "replay_active", "replay_death_time", "replay_post_death_seconds",
		"selected_attachment_gun_id", "selected_attachment_type", "dragging", "drag_ghost",
		"drag_layer", "mouse_unlocked", "movement_state", "match_payload", "loadout_busy",
		"equip_request_token", "weapon_swap_token", "grenade_animation_track",
		"grenade_held_model", "grenade_motion_state", "grenade_previous_camera_type",
		"suppression_intensity", "preview_attachment",
	}
	local initial_state = {}
	for _, key in mutable_state_keys do
		initial_state[key] = rawget(application, key)
		rawset(application, key, nil)
	end
	local store = StateStore.New(initial_state, mutable_state_keys)
	application = StateStore.BindFacade(store, application)
	application.state_store = store

	local function bind_scope(scope_name: string, field_names: string)
		local fields = {}
		for field_name in string.gmatch(field_names, "%S+") do
			table.insert(fields, field_name)
		end
		return StateStore.BindScope(store, application, scope_name, fields)
	end

	local ui_flow_state = bind_scope("UiFlowState", "ui_flow_state menu_open shop_open attachments_open menu_unlocked_by_death respawn_menu_pending")
	application.ui_flow = UiStateMachine.New(ui_flow_state)

	local scopes = {
		suppression = bind_scope("SuppressionController", "active_gun ApplySuppression menu_open player replay_active suppression_intensity"),
		death_replay = bind_scope("DeathReplayController", "equipped menu_open player RecordReplayShot remotes Render replay_active replay_capture_pending replay_death_time replay_post_death_seconds SkipDeathReplay StartDeathReplay"),
		remote_projectile = bind_scope("RemoteProjectileController", "ApplySuppression player RecordReplayShot remotes replay_active"),
		grenade = bind_scope("GrenadeController", "active_gun active_gun_id active_slot active_utility_id attachments_open EquipGrenade EquipSlot equipped grenade_animation_track grenade_held_model grenade_motion_state grenade_previous_camera_type grenade_throw_pending menu_open movement_state pending_utility_slot pending_utility_use player ragdolled remotes Render ReplicatedStorage RunService shop_open status_message SyncMouse ThrowGrenade ui_flow UnequipGrenade UseActiveUtility"),
		ragdoll = bind_scope("RagdollController", "active_gun active_gun_id active_slot active_utility_id EquipSlot equipped grenade_throw_pending pending_utility_slot pending_utility_use player ragdolled remotes Render SyncMouse UnequipGrenade"),
		state = bind_scope("StateController", "active_slot auto_equipped BackpackMap Catalog CELL_GAP CELL_SIZE dragging EquipSlot FormatTime GRID_COLUMNS GridPixelSize GRID_ROWS IsPacked managers menu_open Owns player remotes Render RequestState ServerNow shop_state state_received_at status_message weapon_attachments WeaponData WeaponName"),
		mouse = bind_scope("MouseController", "active_utility_id attachments_open default_mouse_behavior default_mouse_icon_enabled equipped menu_open mouse_unlocked Render RunService SetMouseUnlocked shop_open SyncMouse UserInputService"),
		loadout = bind_scope("LoadoutController", "active_gun active_gun_id active_slot active_utility_id CanStartMatch CleanupCameraViewmodels DestroyAllGunManagers EquipGrenade equip_request_token EquipSlot equipped gun_manager loadout_busy managers menu_open movement_state pending_utility_slot pending_utility_use player ragdolled RecordReplayShot RefreshActiveWeapon remotes Render RunService SetMenuOpen shop_state StartMatch status_message SyncMouse ui_flow UnequipCurrent UnequipGrenade weapon_attachments weapon_swap_token"),
		death_flow = bind_scope("LoadoutDeathFlow", "active_gun active_gun_id active_slot attachments_open death_fade_alpha DestroyAllGunManagers equipped has_spawned_once menu_open menu_unlocked_by_death menu_view player preview_attachment remotes Render replay_active replay_capture_pending replay_death_time replay_post_death_seconds respawn_menu_pending SetMenuOpen shop_open StartDeathReplay SyncMouse ui_flow"),
		loadout_menu = bind_scope("LoadoutMenuController", "active_gun active_gun_id attachment_modifier attachments_open ClearAttachmentPreview ClearDragGhost dragging GetSelectedAttachmentGun managers menu_open menu_unlocked_by_death menu_view OpenMenuView preview_attachment Render ReplicatedStorage RequestState selected_attachment_gun_id selected_attachment_type SetAttachmentPreview SetAttachmentsOpen SetMenuOpen SetSelectedAttachmentGun SetSelectedAttachmentType SetShopOpen SetWeaponAttachment shop_open shop_state status_message SyncMouse ui_flow UnequipGrenade weapon_attachments WeaponName"),
		drag = bind_scope("DragController", "CELL_GAP CELL_SIZE ClearDragGhost drag_ghost drag_layer dragging DropDrag GRID_COLUMNS GridPixelSize GRID_ROWS gui player RefreshActiveWeapon Render RequestState RunService shop_state StartDrag UserInputService WeaponData"),
		ui = bind_scope("Ui", "active_slot active_utility_id attachments_open CanStartMatch death_fade_alpha EquipSlot equipped gui match_payload menu_open menu_view OpenMenuView player replay_active replay_capture_pending shop_open shop_state StartMatch VoteMatchMode WeaponName"),
		ui_attachments = bind_scope("UiAttachments", "active_gun_id attachment_modifier ClearAttachmentPreview GetSelectedAttachmentGun managers preview_attachment ReplicatedStorage selected_attachment_type SetAttachmentPreview SetSelectedAttachmentGun SetSelectedAttachmentType SetWeaponAttachment shop_state weapon_attachments WeaponName"),
		ui_inventory = bind_scope("UiShopInventory", "attachment_modifier ReplicatedStorage CELL_GAP CELL_SIZE FormatTime GRID_COLUMNS GridPixelSize GRID_ROWS IsPacked Owns RefreshActiveWeapon RequestState ServerNow shop_state StartDrag status_message WeaponData"),
		movement = bind_scope("MovementController", "active_gun attachments_open managers menu_open movement_state player ragdolled remotes shop_open UserInputService"),
		footstep = bind_scope("FootstepController", "movement_state player RunService"),
		hvt = bind_scope("HvtController", "match_payload player Players UpdateHvtMarker"),
		match = bind_scope("MatchController", "match_payload remotes Render UpdateHvtMarker VoteMatchMode"),
	}

	HitFeedbackController.Setup(remotes)
	SuppressionController.Setup(scopes.suppression)
	DeathReplayController.Setup(scopes.death_replay)
	RemoteProjectileController.Setup(scopes.remote_projectile)
	GrenadeController.Setup(scopes.grenade)
	RagdollController.Setup(scopes.ragdoll)
	StateController.Setup(scopes.state)
	MouseController.Setup(scopes.mouse)
	LoadoutController.Setup(scopes.loadout, scopes.death_flow, scopes.loadout_menu)
	DragController.Setup(scopes.drag)
	Ui.Setup(scopes.ui)

	local function can_accept_gameplay_input()
		return not application.ragdolled and application.ui_flow:CanAcceptWeaponInput()
	end
	local input_actions = InputActions.New(function()
		return application.active_gun
	end, can_accept_gameplay_input)

	local function dispatch_primary_action(phase)
		if phase == "Pressed" then
			if application.pending_utility_slot then
				application.pending_utility_use = true
				return
			end
			if application.active_utility_id and application.UseActiveUtility then
				application.UseActiveUtility()
				return
			end
		end
		if phase == "Released" then
			application.DropDrag()
		end
		input_actions:Dispatch("Fire", phase)
	end

	local bindings = {
		ToggleMouseLock = { key_codes = { Enum.KeyCode.LeftAlt, Enum.KeyCode.RightAlt }, context = "global" },
		Reload = { key_codes = { Enum.KeyCode.R }, context = "gameplay" },
		CommandTarget = { key_codes = { Enum.KeyCode.J }, context = "gameplay" },
		Fire = { key_codes = { Enum.KeyCode.MouseLeftButton }, context = "gameplay" },
		Aim = { key_codes = { Enum.KeyCode.MouseRightButton }, context = "gameplay" },
	}
	local handlers = {
		ToggleMouseLock = { Pressed = function()
			application.SetMouseUnlocked(not application.mouse_unlocked)
		end },
		Reload = { Pressed = function()
			input_actions:Dispatch("Reload", "Pressed")
		end },
		CommandTarget = { Pressed = function()
			input_actions:Dispatch("CommandTarget", "Pressed")
		end },
		Fire = {
			Pressed = function()
				dispatch_primary_action("Pressed")
			end,
			Released = function()
				dispatch_primary_action("Released")
			end,
		},
		Aim = {
			Pressed = function()
				input_actions:Dispatch("Aim", "Pressed")
			end,
			Released = function()
				input_actions:Dispatch("Aim", "Released")
			end,
		},
	}
	for _, slot in LoadoutSlots.GetAll() do
		local slot_id = slot.id
		local action_name = "EquipSlot" .. tostring(slot_id)
		bindings[action_name] = { key_codes = { slot.key_code }, context = "gameplay" }
		handlers[action_name] = { Pressed = function()
			application.EquipSlot(slot_id)
		end }
	end
	application.input_controller = InputController.New(UserInputService, bindings, handlers, function(context_name)
		return context_name == "global" or can_accept_gameplay_input()
	end)

	MovementController.Setup(scopes.movement)
	FootstepController.Setup(scopes.footstep)
	HvtController.Setup(scopes.hvt)
	MatchController.Setup(scopes.match)

	application.Render = function()
		Ui.Render(scopes.ui, scopes.ui_attachments, scopes.ui_inventory)
	end

	StateController.Start(scopes.state)
end

return Main
