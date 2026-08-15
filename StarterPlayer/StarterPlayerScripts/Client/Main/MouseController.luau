local MouseController = {}

function MouseController.Setup(scope)
	local function desired_mouse_state()
		if scope.menu_open or scope.shop_open or scope.attachments_open or scope.mouse_unlocked then
			return Enum.MouseBehavior.Default, true
		elseif scope.equipped or scope.active_utility_id then
			return Enum.MouseBehavior.LockCenter, false
		end
		return scope.default_mouse_behavior, scope.default_mouse_icon_enabled
	end

	function scope.SyncMouse()
		local behavior, icon_enabled = desired_mouse_state()
		if scope.UserInputService.MouseBehavior ~= behavior then
			scope.UserInputService.MouseBehavior = behavior
		end
		if scope.UserInputService.MouseIconEnabled ~= icon_enabled then
			scope.UserInputService.MouseIconEnabled = icon_enabled
		end
	end

	function scope.SetMouseUnlocked(value)
		scope.mouse_unlocked = value == true
		scope.SyncMouse()
		if scope.Render then
			scope.Render()
		end
	end

	scope.RunService.RenderStepped:Connect(function()
		if scope.menu_open or scope.shop_open or scope.attachments_open or scope.mouse_unlocked or scope.equipped or scope.active_utility_id then
			scope.SyncMouse()
		end
	end)
end
return MouseController
