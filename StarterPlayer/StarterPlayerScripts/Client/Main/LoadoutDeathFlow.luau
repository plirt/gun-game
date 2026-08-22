type UiFlow = {
	OpenRespawnMenu: (UiFlow) -> (),
	IsRespawnMenuPending: (UiFlow) -> boolean,
	SetMenuUnlockedByDeath: (UiFlow, boolean) -> (),
	SetRespawnMenuPending: (UiFlow, boolean) -> (),
	Set: (UiFlow, string) -> boolean,
}
type WeaponSessionView = {
	GetActiveGunId: (WeaponSessionView) -> string?,
	ClearAll: (WeaponSessionView) -> (),
}
type LoadoutCommands = {
	DestroyAllGunManagers: (LoadoutCommands) -> (),
}
type MenuCommands = {
	SetAttachmentsOpen: (MenuCommands, boolean) -> (),
	SetMenuOpen: (MenuCommands, boolean) -> (),
}
type ReplayController = {
	IsCapturePending: (ReplayController) -> boolean,
	IsActive: (ReplayController) -> boolean,
	SetDeathTime: (ReplayController, number) -> (),
	SetCapturePending: (ReplayController, boolean) -> (),
	GetPostDeathSeconds: (ReplayController) -> number,
	Start: (ReplayController, () -> ()) -> boolean,
}
export type Dependencies = {
	player: Player,
	weapon_equip_remote: RemoteEvent,
	ui_flow: UiFlow,
	weapon_session: WeaponSessionView,
	loadout_controller: LoadoutCommands,
	menu_controller: MenuCommands,
	replay_controller: ReplayController,
	sync_mouse: () -> (),
	render: () -> (),
}

local LoadoutDeathFlow = {}
LoadoutDeathFlow.__index = LoadoutDeathFlow

local CHARACTER_GUN_NAME = "EquippedCharacterGun"
local DEATH_FADE_IN_STEPS = 8
local RESPAWN_FADE_OUT_STEPS = 14
local DEATH_FADE_STEP_TIME = 0.03
local RESPAWN_FADE_STEP_TIME = 0.035

function LoadoutDeathFlow.New(dependencies: Dependencies)
	return setmetatable({
		dependencies = dependencies,
		death_fade_alpha = 0,
		has_spawned_once = false,
		fade_token = 0,
		replay_capture_token = 0,
		connections = {},
	}, LoadoutDeathFlow)
end

function LoadoutDeathFlow:SetDeathFade(alpha: number)
	self.death_fade_alpha = math.clamp(alpha, 0, 1)
	self.dependencies.render()
end

function LoadoutDeathFlow:GetDeathFadeAlpha(): number
	return self.death_fade_alpha
end

function LoadoutDeathFlow:TweenDeathFade(target_alpha: number, steps: number, step_time: number)
	self.fade_token += 1
	local token = self.fade_token
	local start_alpha = self.death_fade_alpha
	for step = 1, steps do
		task.delay(step * step_time, function()
			if self.fade_token ~= token then
				return
			end
			local progress = step / steps
			self:SetDeathFade(start_alpha + (target_alpha - start_alpha) * progress)
		end)
	end
end

function LoadoutDeathFlow:OpenRespawnMenu()
	local dependencies = self.dependencies
	dependencies.ui_flow:OpenRespawnMenu()
	dependencies.sync_mouse()
	dependencies.render()
end

local function hide_local_character_gun_part(instance)
	if instance:IsA("BasePart") then
		instance.LocalTransparencyModifier = 1
	end
end

local function is_local_character_gun_descendant(instance): boolean
	local parent = instance
	while parent do
		if parent.Name == CHARACTER_GUN_NAME then
			return true
		end
		parent = parent.Parent
	end
	return false
end

function LoadoutDeathFlow:HideLocalCharacterGun(character)
	local gun = character and character:FindFirstChild(CHARACTER_GUN_NAME)
	if not gun then
		return
	end
	hide_local_character_gun_part(gun)
	for _, descendant in gun:GetDescendants() do
		hide_local_character_gun_part(descendant)
	end
end

function LoadoutDeathFlow:IsDeathFadeBlocking(): boolean
	local replay_controller = self.dependencies.replay_controller
	return self.death_fade_alpha > 0.02
		or self.dependencies.ui_flow:IsRespawnMenuPending()
		or replay_controller:IsCapturePending()
		or replay_controller:IsActive()
end

function LoadoutDeathFlow:ResetActiveWeaponOnDeath()
	local dependencies = self.dependencies
	local weapon_session = dependencies.weapon_session
	local active_gun_id = weapon_session:GetActiveGunId()
	dependencies.loadout_controller:DestroyAllGunManagers()
	dependencies.weapon_equip_remote:FireServer(active_gun_id or "", false)
	weapon_session:ClearAll()
	dependencies.menu_controller:SetAttachmentsOpen(false)
	dependencies.ui_flow:SetMenuUnlockedByDeath(true)
end

function LoadoutDeathFlow:BindCharacter(character)
	local dependencies = self.dependencies
	local replay_controller = dependencies.replay_controller
	self:HideLocalCharacterGun(character)
	if self.has_spawned_once then
		if replay_controller:IsActive() or replay_controller:IsCapturePending() then
			task.spawn(function()
				while replay_controller:IsActive() or replay_controller:IsCapturePending() do
					task.wait(0.05)
				end
				self:OpenRespawnMenu()
				self:TweenDeathFade(0, RESPAWN_FADE_OUT_STEPS, RESPAWN_FADE_STEP_TIME)
			end)
		else
			self:OpenRespawnMenu()
			self:TweenDeathFade(0, RESPAWN_FADE_OUT_STEPS, RESPAWN_FADE_STEP_TIME)
		end
	else
		self.has_spawned_once = true
		dependencies.ui_flow:Set("menu")
	end

	table.insert(self.connections, character.ChildAdded:Connect(function(child)
		if child.Name == CHARACTER_GUN_NAME then
			self:HideLocalCharacterGun(character)
			task.defer(function()
				self:HideLocalCharacterGun(character)
			end)
		end
	end))
	table.insert(self.connections, character.DescendantAdded:Connect(function(descendant)
		if is_local_character_gun_descendant(descendant) then
			hide_local_character_gun_part(descendant)
		end
	end))

	local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 5)
	if humanoid then
		table.insert(self.connections, humanoid.Died:Connect(function()
			dependencies.ui_flow:Set("dying")
			dependencies.ui_flow:SetRespawnMenuPending(true)
			self:ResetActiveWeaponOnDeath()
			local function complete_death_sequence()
				self:TweenDeathFade(1, DEATH_FADE_IN_STEPS, DEATH_FADE_STEP_TIME)
				dependencies.menu_controller:SetMenuOpen(true)
			end
			self.replay_capture_token += 1
			local capture_token = self.replay_capture_token
			replay_controller:SetDeathTime(os.clock())
			replay_controller:SetCapturePending(true)
			dependencies.render()
			task.delay(replay_controller:GetPostDeathSeconds(), function()
				if self.replay_capture_token ~= capture_token or not replay_controller:IsCapturePending() then
					return
				end
				replay_controller:SetCapturePending(false)
				replay_controller:Start(complete_death_sequence)
			end)
		end))
	end
end

function LoadoutDeathFlow:Start()
	local player = self.dependencies.player
	if player.Character then
		self:BindCharacter(player.Character)
	end
	table.insert(self.connections, player.CharacterAdded:Connect(function(character)
		self:BindCharacter(character)
	end))
end

function LoadoutDeathFlow:Destroy()
	self.fade_token += 1
	self.replay_capture_token += 1
	for _, connection in self.connections do
		connection:Disconnect()
	end
	table.clear(self.connections)
end

return LoadoutDeathFlow
