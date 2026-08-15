local LoadoutDeathFlow = {}

local CHARACTER_GUN_NAME = "EquippedCharacterGun"
local DEATH_FADE_IN_STEPS = 8
local RESPAWN_FADE_OUT_STEPS = 14
local DEATH_FADE_STEP_TIME = 0.03
local RESPAWN_FADE_STEP_TIME = 0.035

function LoadoutDeathFlow.Setup(scope)
	local flow = {}
	local fade_token = 0
	local replay_capture_token = 0

	local function set_death_fade(alpha)
		scope.death_fade_alpha = math.clamp(alpha, 0, 1)
		if scope.Render then
			scope.Render()
		end
	end

	local function tween_death_fade(target_alpha, steps, step_time)
		fade_token += 1
		local token = fade_token
		local start_alpha = scope.death_fade_alpha or 0
		for step = 1, steps do
			task.delay(step * step_time, function()
				if fade_token ~= token then
					return
				end
				local progress = step / steps
				set_death_fade(start_alpha + (target_alpha - start_alpha) * progress)
			end)
		end
	end

	local function open_respawn_menu()
		if scope.ui_flow then
			scope.ui_flow:Set("menu")
		end
		scope.menu_unlocked_by_death = true
		scope.menu_open = true
		scope.menu_view = nil
		scope.shop_open = false
		scope.attachments_open = false
		scope.respawn_menu_pending = false
		if scope.SyncMouse then
			scope.SyncMouse()
		end
		if scope.Render then
			scope.Render()
		end
	end

	local function hide_local_character_gun_part(instance)
		if instance:IsA("BasePart") then
			instance.LocalTransparencyModifier = 1
		end
	end

	local function is_local_character_gun_descendant(instance)
		local parent = instance
		while parent do
			if parent.Name == CHARACTER_GUN_NAME then
				return true
			end
			parent = parent.Parent
		end
		return false
	end

	function flow.HideLocalCharacterGun(character)
		local gun = character and character:FindFirstChild(CHARACTER_GUN_NAME)
		if not gun then
			return
		end
		hide_local_character_gun_part(gun)
		for _, descendant in gun:GetDescendants() do
			hide_local_character_gun_part(descendant)
		end
	end

	function flow.IsDeathFadeBlocking()
		return (scope.death_fade_alpha or 0) > 0.02
			or scope.respawn_menu_pending == true
			or scope.replay_capture_pending == true
			or scope.replay_active == true
	end

	local function reset_active_weapon_on_death()
		scope.firing = false
		if scope.DestroyAllGunManagers then
			scope.DestroyAllGunManagers()
		elseif scope.active_gun then
			scope.active_gun:SetAiming(false)
			scope.active_gun.trigger_held = false
			scope.active_gun.equipping = false
			scope.active_gun.unequipping = false
			scope.active_gun:Unequip()
		end
		scope.remotes.WeaponEquip:FireServer(scope.active_gun_id or "", false)
		scope.equipped = false
		scope.active_slot = nil
		scope.active_gun_id = nil
		scope.active_gun = nil
		scope.menu_view = nil
		scope.shop_open = false
		scope.attachments_open = false
		scope.preview_attachment = nil
		scope.menu_unlocked_by_death = true
	end

	local function show_menu_after_death()
		if scope.SetMenuOpen then
			scope.SetMenuOpen(true)
			return
		end
		if scope.SyncMouse then
			scope.SyncMouse()
		end
		if scope.Render then
			scope.Render()
		end
	end

	local function bind_character(character)
		flow.HideLocalCharacterGun(character)
		if scope.has_spawned_once then
			if scope.replay_active or scope.replay_capture_pending then
				task.spawn(function()
					while scope.replay_active or scope.replay_capture_pending do
						task.wait(0.05)
					end
					open_respawn_menu()
					tween_death_fade(0, RESPAWN_FADE_OUT_STEPS, RESPAWN_FADE_STEP_TIME)
				end)
			else
				open_respawn_menu()
				tween_death_fade(0, RESPAWN_FADE_OUT_STEPS, RESPAWN_FADE_STEP_TIME)
			end
		else
			scope.has_spawned_once = true
			if scope.ui_flow then
				scope.ui_flow:Set("menu")
			end
		end
		character.ChildAdded:Connect(function(child)
			if child.Name == CHARACTER_GUN_NAME then
				flow.HideLocalCharacterGun(character)
				task.defer(flow.HideLocalCharacterGun, character)
			end
		end)
		character.DescendantAdded:Connect(function(descendant)
			if is_local_character_gun_descendant(descendant) then
				hide_local_character_gun_part(descendant)
			end
		end)
		local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 5)
		if humanoid then
			humanoid.Died:Connect(function()
		if scope.ui_flow then
			scope.ui_flow:Set("dying")
				end
				scope.respawn_menu_pending = true
				reset_active_weapon_on_death()
				local function complete_death_sequence()
					tween_death_fade(1, DEATH_FADE_IN_STEPS, DEATH_FADE_STEP_TIME)
					show_menu_after_death()
				end
				replay_capture_token += 1
				local capture_token = replay_capture_token
				scope.replay_death_time = os.clock()
				scope.replay_capture_pending = scope.StartDeathReplay ~= nil
				if scope.Render then
					scope.Render()
				end
				if scope.StartDeathReplay then
					local post_death_seconds = scope.replay_post_death_seconds or 3
					task.delay(post_death_seconds, function()
						if replay_capture_token ~= capture_token or not scope.replay_capture_pending then
							return
						end
						scope.replay_capture_pending = false
						scope.StartDeathReplay(complete_death_sequence)
					end)
				else
					complete_death_sequence()
				end
			end)
		end
	end

	if scope.player.Character then
		bind_character(scope.player.Character)
	end
	scope.player.CharacterAdded:Connect(bind_character)

	return flow
end

return LoadoutDeathFlow
