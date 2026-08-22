export type DragState = {
	gun_id: string,
	from_backpack: boolean,
	width: number,
	height: number,
	drag_offset: Vector2,
}
type WeaponData = {
	width: number?,
	height: number?,
	display_name: string?,
}
type LoadoutState = {
	WeaponData: (LoadoutState, string) -> WeaponData,
	GetGridMetrics: (LoadoutState) -> (number, number, number, number),
	GridPixelSize: (LoadoutState, number) -> number,
	PlaceBackpackItem: (LoadoutState, string, number, number) -> (),
	RemoveBackpackItem: (LoadoutState, string) -> (),
	Request: (LoadoutState, string?, unknown?) -> (),
}
export type Dependencies = {
	player: Player,
	gui: ScreenGui,
	run_service: typeof(game:GetService("RunService")),
	user_input_service: typeof(game:GetService("UserInputService")),
	loadout_state: LoadoutState,
	refresh_active_weapon: () -> (),
	render: () -> (),
}

local DragController = {}
DragController.__index = DragController

function DragController.New(dependencies: Dependencies)
	return setmetatable({
		dependencies = dependencies,
		dragging = nil :: DragState?,
		drag_ghost = nil,
		drag_layer = nil,
		drag_render_connection = nil,
	}, DragController)
end

function DragController:IsDragging(): boolean
	return self.dragging ~= nil
end

function DragController:GetDragging(): DragState?
	return self.dragging
end

function DragController:GetDragLayer(): ScreenGui
	if self.drag_layer and self.drag_layer.Parent then
		return self.drag_layer
	end
	local layer = Instance.new("ScreenGui")
	layer.Name = "GunDragLayer"
	layer.ResetOnSpawn = false
	layer.IgnoreGuiInset = false
	layer.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	layer.SafeAreaCompatibility = Enum.SafeAreaCompatibility.FullscreenExtension
	layer.ClipToDeviceSafeArea = true
	layer.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	layer.DisplayOrder = 100
	layer.Parent = self.dependencies.player:WaitForChild("PlayerGui")
	self.drag_layer = layer
	return layer
end

function DragController:Clear()
	if self.drag_render_connection then
		self.drag_render_connection:Disconnect()
		self.drag_render_connection = nil
	end
	if self.drag_ghost then
		self.drag_ghost:Destroy()
		self.drag_ghost = nil
	end
end

function DragController:StartDrag(gun_id: string, from_backpack: boolean, input: InputObject?, item_x: number?, item_y: number?)
	local dependencies = self.dependencies
	local loadout_state = dependencies.loadout_state
	local weapon = loadout_state:WeaponData(gun_id)
	local width = weapon.width or 1
	local height = weapon.height or 1
	local drag_offset = Vector2.zero
	local cell_size, cell_gap = loadout_state:GetGridMetrics()

	if from_backpack and input and item_x and item_y then
		local grid = dependencies.gui:FindFirstChild("BackpackGrid", true)
		if grid then
			local step = cell_size + cell_gap
			local item_top_left = grid.AbsolutePosition + Vector2.new((item_x - 1) * step, (item_y - 1) * step)
			local mouse = Vector2.new(input.Position.X, input.Position.Y)
			drag_offset = mouse - item_top_left
			drag_offset = Vector2.new(
				math.clamp(drag_offset.X, 0, loadout_state:GridPixelSize(width)),
				math.clamp(drag_offset.Y, 0, loadout_state:GridPixelSize(height))
			)
		end
	end

	self.dragging = {
		gun_id = gun_id,
		from_backpack = from_backpack == true,
		width = width,
		height = height,
		drag_offset = drag_offset,
	}
	self:Clear()

	local ghost = Instance.new("Frame")
	ghost.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	ghost.BackgroundTransparency = 0.18
	ghost.BorderColor3 = Color3.fromRGB(0, 0, 0)
	ghost.BorderSizePixel = 1
	ghost.Size = UDim2.fromOffset(loadout_state:GridPixelSize(width), loadout_state:GridPixelSize(height))
	ghost.ZIndex = 100
	ghost.Active = false

	local text = Instance.new("TextLabel")
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.GothamBold
	text.Text = weapon.display_name or gun_id
	text.TextColor3 = Color3.fromRGB(0, 0, 0)
	text.TextSize = 12
	text.Size = UDim2.fromScale(1, 1)
	text.ZIndex = 101
	text.Parent = ghost

	self.drag_ghost = ghost
	ghost.Parent = self:GetDragLayer()
	self.drag_render_connection = dependencies.run_service.RenderStepped:Connect(function()
		if not self.drag_ghost or not self.dragging then
			self:Clear()
			return
		end
		local mouse = dependencies.user_input_service:GetMouseLocation()
		local offset = self.dragging.drag_offset or Vector2.zero
		self.drag_ghost.Position = UDim2.fromOffset(mouse.X - offset.X, mouse.Y - offset.Y)
	end)
end

function DragController:Cancel()
	self.dragging = nil
	self:Clear()
end

function DragController:FinishLocalDrop()
	self:Cancel()
	self.dependencies.render()
end

function DragController:Drop()
	local dragging = self.dragging
	if not dragging then
		return
	end
	local dependencies = self.dependencies
	local loadout_state = dependencies.loadout_state
	local grid = dependencies.gui:FindFirstChild("BackpackGrid", true)
	local mouse = dependencies.user_input_service:GetMouseLocation()
	local action = nil
	local payload = nil
	if grid then
		local offset = dragging.drag_offset or Vector2.zero
		local mouse_inside_grid = mouse.X >= grid.AbsolutePosition.X
			and mouse.Y >= grid.AbsolutePosition.Y
			and mouse.X <= grid.AbsolutePosition.X + grid.AbsoluteSize.X
			and mouse.Y <= grid.AbsolutePosition.Y + grid.AbsoluteSize.Y
		if mouse_inside_grid then
			local cell_size, cell_gap, grid_columns, grid_rows = loadout_state:GetGridMetrics()
			local top_left_x = mouse.X - offset.X - grid.AbsolutePosition.X
			local top_left_y = mouse.Y - offset.Y - grid.AbsolutePosition.Y
			local step = cell_size + cell_gap
			local x = math.floor((top_left_x + step * 0.5) / step) + 1
			local y = math.floor((top_left_y + step * 0.5) / step) + 1
			x = math.clamp(x, 1, math.max(1, grid_columns - dragging.width + 1))
			y = math.clamp(y, 1, math.max(1, grid_rows - dragging.height + 1))
			loadout_state:PlaceBackpackItem(dragging.gun_id, x, y)
			action = "PlaceBackpack"
			payload = { gun_id = dragging.gun_id, x = x, y = y }
		elseif dragging.from_backpack then
			loadout_state:RemoveBackpackItem(dragging.gun_id)
			action = "RemoveBackpack"
			payload = { gun_id = dragging.gun_id }
		end
	end
	self:FinishLocalDrop()
	if action then
		task.spawn(function()
			loadout_state:Request(action, payload)
			dependencies.refresh_active_weapon()
		end)
	end
end

function DragController:Destroy()
	self:Clear()
	if self.drag_layer then
		self.drag_layer:Destroy()
		self.drag_layer = nil
	end
end

return DragController
