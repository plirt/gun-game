local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Framework = ReplicatedStorage.Modules.Shared.Framework
local NetworkProtocol = require(Framework.NetworkProtocol)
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
	NetworkProtocol.WaitForClient(remotes)

	local ShopState = require(script.ShopState)
	local MouseController = require(script.MouseController)
	local LoadoutController = require(script.LoadoutController)
	local LoadoutDeathFlow = require(script.LoadoutDeathFlow)
	local LoadoutMenuController = require(script.LoadoutMenuController)
	local DeathReplayController = require(script.DeathReplayController)
	local DragController = require(script.DragController)
	local GrenadeController = require(script.GrenadeController)
	local Ui = require(script.Ui)
	local UiFlowState = require(script.UiFlowState)
	local WeaponSession = require(script.WeaponSession)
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

	local ui_flow = UiFlowState.New()
	local weapon_session = WeaponSession.New()

	local shop_state
	local mouse_controller
	local loadout_controller
	local death_flow
	local menu_controller
	local replay_controller
	local drag_controller
	local grenade_controller
	local movement_controller
	local match_controller
	local hvt_controller
	local ragdoll_controller

	local function is_ragdolled(): boolean
		return ragdoll_controller ~= nil
			and ragdoll_controller:IsRagdolled()
			or player:GetAttribute("ragdolled") == true
	end

	local function render()
		if not shop_state
			or not menu_controller
			or not replay_controller
			or not death_flow
			or not match_controller
			or not loadout_controller
			or not drag_controller
		then
			return
		end
		local ui_snapshot = ui_flow:GetSnapshot()
		local shop_snapshot = shop_state:GetSnapshot()
		local cell_size, cell_gap, grid_columns, grid_rows = shop_state:GetGridMetrics()
		local view = {
			gui = gui,
			player = player,
			shop_state = shop_snapshot,
			menu_open = ui_snapshot.menu_open,
			shop_open = ui_snapshot.shop_open,
			attachments_open = ui_snapshot.attachments_open,
			menu_view = ui_snapshot.menu_view,
			active_slot = weapon_session:GetActiveSlot(),
			active_utility_id = weapon_session:GetActiveUtilityId(),
			equipped = weapon_session:IsEquipped(),
			replay_active = replay_controller:IsActive(),
			replay_capture_pending = replay_controller:IsCapturePending(),
			death_fade_alpha = death_flow:GetDeathFadeAlpha(),
			match_payload = match_controller:GetPayload(),
			WeaponName = function(gun_id)
				return shop_state:WeaponName(gun_id)
			end,
			EquipSlot = function(slot)
				return loadout_controller:EquipSlot(slot)
			end,
			CanStartMatch = function()
				return loadout_controller:CanStartMatch()
			end,
			StartMatch = function()
				return loadout_controller:StartMatch()
			end,
			OpenMenuView = function(menu_view)
				menu_controller:OpenMenuView(menu_view)
			end,
			VoteMatchMode = function(mode_id)
				match_controller:Vote(mode_id)
			end,
		}
		local attachment_view = {
			ReplicatedStorage = ReplicatedStorage,
			attachment_modifier = AttachmentModifier,
			shop_state = shop_snapshot,
			active_gun_id = weapon_session:GetActiveGunId(),
			GetGunModel = function(gun_id)
				return weapon_session:GetGunModel(gun_id)
			end,
			GetWeaponAttachments = function(gun_id)
				return weapon_session:GetAttachments(gun_id)
			end,
			selected_attachment_type = menu_controller:GetSelectedAttachmentType(),
			preview_attachment = menu_controller:GetAttachmentPreview(),
			WeaponName = view.WeaponName,
			GetSelectedAttachmentGun = function()
				return menu_controller:GetSelectedAttachmentGun()
			end,
			SetSelectedAttachmentGun = function(gun_id)
				menu_controller:SetSelectedAttachmentGun(gun_id)
			end,
			SetSelectedAttachmentType = function(attachment_type)
				menu_controller:SetSelectedAttachmentType(attachment_type)
			end,
			SetAttachmentPreview = function(gun_id, attachment_type, attachment_name)
				menu_controller:SetAttachmentPreview(gun_id, attachment_type, attachment_name)
			end,
			ClearAttachmentPreview = function(gun_id, attachment_type, attachment_name)
				menu_controller:ClearAttachmentPreview(gun_id, attachment_type, attachment_name)
			end,
			SetWeaponAttachment = function(gun_id, attachment_type, attachment_name)
				menu_controller:SetWeaponAttachment(gun_id, attachment_type, attachment_name)
			end,
		}
		local inventory_view = {
			ReplicatedStorage = ReplicatedStorage,
			attachment_modifier = AttachmentModifier,
			CELL_SIZE = cell_size,
			CELL_GAP = cell_gap,
			GRID_COLUMNS = grid_columns,
			GRID_ROWS = grid_rows,
			shop_state = shop_snapshot,
			status_message = shop_state:GetStatus(),
			WeaponData = function(gun_id)
				return shop_state:WeaponData(gun_id)
			end,
			Owns = function(gun_id)
				return shop_state:Owns(gun_id)
			end,
			IsPacked = function(gun_id)
				return shop_state:IsPacked(gun_id)
			end,
			ServerNow = function()
				return shop_state:ServerNow()
			end,
			FormatTime = function(seconds)
				return shop_state:FormatTime(seconds)
			end,
			GridPixelSize = function(cells)
				return shop_state:GridPixelSize(cells)
			end,
			RequestState = function(action, payload)
				shop_state:Request(action, payload)
			end,
			StartDrag = function(gun_id, from_backpack, input, item_x, item_y)
				drag_controller:StartDrag(gun_id, from_backpack, input, item_x, item_y)
			end,
			RefreshActiveWeapon = function()
				loadout_controller:RefreshActiveWeapon()
			end,
		}
		Ui.Render(view, attachment_view, inventory_view)
	end

	replay_controller = DeathReplayController.New({
		player = player,
		replay_camera_remote = remotes:WaitForChild("ReplayCameraSnapshot"),
		death_replay_data_remote = remotes:WaitForChild("DeathReplayData"),
		ui_flow = ui_flow,
		weapon_session = weapon_session,
		render = render,
	})

	local suppression_controller = SuppressionController.New(
		player,
		weapon_session,
		ui_flow,
		function()
			return replay_controller:IsActive()
		end
	)

	RemoteProjectileController.New({
		player = player,
		remotes = remotes,
		is_replay_active = function()
			return replay_controller:IsActive()
		end,
		record_replay_shot = function(shooter, gun_name, origin, direction, config)
			replay_controller:RecordShot(shooter, gun_name, origin, direction, config)
		end,
		apply_suppression = function(strength, incoming_direction)
			suppression_controller:Apply(strength, incoming_direction)
		end,
	})

	mouse_controller = MouseController.New(
		UserInputService,
		RunService,
		ui_flow,
		weapon_session,
		render
	)

	movement_controller = MovementController.New({
		player = player,
		movement_command_remote = remotes:WaitForChild("MovementCommand"),
		movement_snapshot_remote = remotes:WaitForChild("MovementSnapshot"),
		run_service = RunService,
		user_input_service = UserInputService,
		ui_flow = ui_flow,
		is_ragdolled = is_ragdolled,
		is_aiming = function()
			local active_gun = weapon_session:GetActiveGun()
			return active_gun ~= nil and active_gun.aiming == true
		end,
	})

	grenade_controller = GrenadeController.New({
		player = player,
		grenade_equip_remote = remotes:WaitForChild("GrenadeEquip"),
		grenade_throw_remote = remotes:WaitForChild("GrenadeThrow"),
		grenade_throw_result_remote = remotes:WaitForChild("GrenadeThrowResult"),
		grenade_explode_remote = remotes:WaitForChild("GrenadeExplode"),
		run_service = RunService,
		ui_flow = ui_flow,
		weapon_session = weapon_session,
		is_ragdolled = is_ragdolled,
		get_movement_state = function()
			return movement_controller:GetState()
		end,
		set_status = function(message)
			if shop_state then
				shop_state:SetStatus(message)
			end
		end,
		equip_default = function()
			return loadout_controller:EquipSlot(1, true)
		end,
		sync_mouse = function()
			mouse_controller:Sync()
		end,
		render = render,
	})

	shop_state = ShopState.New({
		player = player,
		shop_request_remote = remotes.ShopRequest,
		shop_updated_remote = remotes.ShopUpdated,
		ui_flow = ui_flow,
		weapon_session = weapon_session,
		equip_slot = function(slot, force)
			return loadout_controller:EquipSlot(slot, force)
		end,
		is_dragging = function()
			return drag_controller ~= nil and drag_controller:IsDragging()
		end,
		render = render,
	})

	loadout_controller = LoadoutController.New({
		gun_factory = {
			Create = function(gun_id, attachments)
				return GunManager.New(gun_id, attachments, {
					movement_state = movement_controller:GetState(),
					record_replay_shot = function(shooter, gun_name, origin, direction, config)
						replay_controller:RecordShot(shooter, gun_name, origin, direction, config)
					end,
				})
			end,
			CleanupCameraViewmodels = GunManager.CleanupCameraViewmodels,
		},
		weapon_session = weapon_session,
		loadout_state = shop_state,
		ui_flow = ui_flow,
		gameplay_policy = {
			GetEquipBlockReason = function()
				if is_ragdolled() then
					return "ragdolled"
				end
				if death_flow ~= nil and death_flow:IsDeathFadeBlocking() then
					return "death"
				end
				return nil
			end,
			IsCharacterAlive = function()
				local character = player.Character
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				return humanoid ~= nil and humanoid.Health > 0
			end,
		},
		utility = {
			Equip = function(slot)
				return grenade_controller:Equip(slot)
			end,
			Unequip = function()
				grenade_controller:Unequip()
			end,
		},
		report_weapon_equipped = function(gun_id, equipped)
			remotes.WeaponEquip:FireServer(gun_id or "", equipped == true)
			local character = player.Character
			if equipped and character and death_flow then
				task.defer(function()
					death_flow:HideLocalCharacterGun(character)
				end)
			end
		end,
		start_mission = function()
			remotes.MissionStart:InvokeServer("Default")
		end,
		sync_mouse = function()
			mouse_controller:Sync()
		end,
		render = render,
	})

	drag_controller = DragController.New({
		player = player,
		gui = gui,
		run_service = RunService,
		user_input_service = UserInputService,
		loadout_state = shop_state,
		refresh_active_weapon = function()
			loadout_controller:RefreshActiveWeapon()
		end,
		render = render,
	})

	menu_controller = LoadoutMenuController.New({
		ui_flow = ui_flow,
		weapon_session = weapon_session,
		loadout_state = shop_state,
		drag_controller = drag_controller,
		attachment_modifier = AttachmentModifier,
		unequip_utility = function()
			grenade_controller:Unequip()
		end,
		sync_mouse = function()
			mouse_controller:Sync()
		end,
		render = render,
	})

	death_flow = LoadoutDeathFlow.New({
		player = player,
		weapon_equip_remote = remotes.WeaponEquip,
		ui_flow = ui_flow,
		weapon_session = weapon_session,
		loadout_controller = loadout_controller,
		menu_controller = menu_controller,
		replay_controller = replay_controller,
		sync_mouse = function()
			mouse_controller:Sync()
		end,
		render = render,
	})

	ragdoll_controller = RagdollController.New({
		player = player,
		ragdoll_remote = remotes:WaitForChild("RagdollState"),
		weapon_equip_remote = remotes.WeaponEquip,
		weapon_session = weapon_session,
		clear_grenade = function()
			grenade_controller:Unequip()
		end,
		equip_default = function()
			loadout_controller:EquipSlot(1, true)
		end,
		sync_mouse = function()
			mouse_controller:Sync()
		end,
		render = render,
	})


	FootstepController.New({
		player = player,
		run_service = RunService,
		get_movement_state = function()
			return movement_controller:GetState()
		end,
	})

	hvt_controller = HvtController.New(Players, player, function()
		return match_controller and match_controller:GetPayload()
	end)
	match_controller = MatchController.New(remotes, render, function(bounty)
		hvt_controller:Update(bounty)
	end)

	local function can_accept_gameplay_input(): boolean
		return not ragdoll_controller:IsRagdolled() and ui_flow:CanAcceptWeaponInput()
	end
	local input_actions = InputActions.New(function()
		return weapon_session:GetInputConsumer()
	end, can_accept_gameplay_input)

	local function dispatch_primary_action(phase)
		if phase == "Pressed" then
			if weapon_session:GetPendingUtilitySlot() then
				weapon_session:SetPendingUtilityUse(true)
				return
			end
			if weapon_session:GetActiveUtilityId() then
				grenade_controller:Use()
				return
			end
		elseif phase == "Released" then
			drag_controller:Drop()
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
			mouse_controller:SetUnlocked(not mouse_controller:IsUnlocked())
		end },
		Reload = { Pressed = function()
			input_actions:Dispatch("Reload", "Pressed")
		end },
		CommandTarget = { Pressed = function()
			input_actions:Dispatch("CommandTarget", "Pressed")
		end },
		Fire = {
			Pressed = function() dispatch_primary_action("Pressed") end,
			Released = function() dispatch_primary_action("Released") end,
		},
		Aim = {
			Pressed = function() input_actions:Dispatch("Aim", "Pressed") end,
			Released = function() input_actions:Dispatch("Aim", "Released") end,
		},
	}
	for _, slot in LoadoutSlots.GetAll() do
		local slot_id = slot.id
		local action_name = "EquipSlot" .. tostring(slot_id)
		bindings[action_name] = { key_codes = { slot.key_code }, context = "gameplay" }
		handlers[action_name] = { Pressed = function()
			loadout_controller:EquipSlot(slot_id)
		end }
	end
	InputController.New(UserInputService, bindings, handlers, function(context_name)
		return context_name == "global" or can_accept_gameplay_input()
	end)

	HitFeedbackController.Setup(remotes)
	suppression_controller:Start()
	mouse_controller:Start()
	ragdoll_controller:Start()
	death_flow:Start()
	match_controller:Start()
	weapon_session:Start(remotes:WaitForChild("WeaponState"))
	shop_state:Start()
	render()
end

return Main
