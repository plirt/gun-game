local UiElements = require(script.Parent.UiElements)
local UiPreviews = require(script.Parent.UiPreviews)
local ShopStateModule = require(script.Parent.ShopState)

local h = UiElements.H
local label = UiElements.Label
local button = UiElements.Button
local panel = UiElements.Panel
local gun_preview = UiPreviews.GunPreview

type ShopSnapshot = ShopStateModule.ShopSnapshot
type WeaponData = ShopStateModule.WeaponData
type AttachmentModifier = {
	ApplyLoadout: (Model, { [string]: string }) -> (),
}
export type View = {
	ReplicatedStorage: typeof(game:GetService("ReplicatedStorage")),
	attachment_modifier: AttachmentModifier,
	CELL_SIZE: number,
	CELL_GAP: number,
	GRID_COLUMNS: number,
	GRID_ROWS: number,
	shop_state: ShopSnapshot?,
	status_message: string,
	WeaponData: (string) -> WeaponData,
	Owns: (string) -> boolean,
	IsPacked: (string) -> boolean,
	ServerNow: () -> number,
	FormatTime: (number) -> string,
	GridPixelSize: (number) -> number,
	RequestState: (string, { [string]: unknown }) -> (),
	StartDrag: (string, boolean, InputObject?, number?, number?) -> (),
	RefreshActiveWeapon: () -> (),
}

local UiShopInventory = {}

local function shop_card(view, gun_id, order)
	local weapon = view.WeaponData(gun_id)
	local owned = view.Owns(gun_id)
	local price = weapon.price or 0
	local can_buy = not owned and (view.shop_state.cash or 0) >= price
	return panel({ Size = UDim2.new(1, 0, 0, 136), LayoutOrder = order }, {
		h("UIPadding", { PaddingTop = UDim.new(0, 10), PaddingBottom = UDim.new(0, 10), PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12) }),
		h("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 12), SortOrder = Enum.SortOrder.LayoutOrder, VerticalAlignment = Enum.VerticalAlignment.Center }),
		gun_preview(view, gun_id),
		h("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -166, 1, 0), LayoutOrder = 2 }, {
			h("UIListLayout", { FillDirection = Enum.FillDirection.Vertical, Padding = UDim.new(0, 7), SortOrder = Enum.SortOrder.LayoutOrder }),
			label(weapon.display_name, 18, Color3.fromRGB(245, 245, 245), true),
			label((weapon.width or 1) .. "x" .. (weapon.height or 1) .. " | " .. (weapon.rarity or ""), 12, Color3.fromRGB(190, 190, 190), false),
			button(owned and "Owned" or ("Buy $" .. tostring(price)), function()
				if not owned and can_buy then
					view.RequestState("BuyGun", { gun_id = gun_id })
				end
			end, 116),
		}),
	})
end

local function stash_cell(view, gun_id, order)
	local weapon = view.WeaponData(gun_id)
	local packed = view.IsPacked(gun_id)
	return panel({ Size = UDim2.new(1, 0, 0, 58), LayoutOrder = order, BackgroundColor3 = packed and Color3.fromRGB(24, 24, 24) or Color3.fromRGB(0, 0, 0) }, {
		h("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }),
		h("TextLabel", {
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamBold,
			Text = weapon.display_name .. "  " .. (weapon.width or 1) .. "x" .. (weapon.height or 1) .. (packed and "  PACKED" or ""),
			TextColor3 = Color3.fromRGB(245, 245, 245),
			TextSize = 13,
			TextXAlignment = Enum.TextXAlignment.Left,
			Size = UDim2.new(1, 0, 1, 0),
			InputBegan = function(input)
				if input.UserInputType == Enum.UserInputType.MouseButton1 then
					view.StartDrag(gun_id, false)
				end
			end,
		}),
	})
end

local function backpack_item(view, item, order)
	local weapon = view.WeaponData(item.gun_id)
	local width = item.width or weapon.width or 1
	local height = item.height or weapon.height or 1
	local x = item.x or 1
	local y = item.y or 1
	local slot_buttons = {
		h("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }),
	}
	if weapon.category == "utility" then
		table.insert(slot_buttons, button("U", function()
			view.RequestState("SetLoadout", { slot = 3, gun_id = item.gun_id })
			view.RefreshActiveWeapon()
		end, 34))
	elseif weapon.category == "melee" then
		table.insert(slot_buttons, button("M", function()
			view.RequestState("SetLoadout", { slot = 4, gun_id = item.gun_id })
			view.RefreshActiveWeapon()
		end, 34))
	else
		table.insert(slot_buttons, button("P", function()
			view.RequestState("SetLoadout", { slot = 1, gun_id = item.gun_id })
			view.RefreshActiveWeapon()
		end, 34))
		table.insert(slot_buttons, button("S", function()
			view.RequestState("SetLoadout", { slot = 2, gun_id = item.gun_id })
			view.RefreshActiveWeapon()
		end, 34))
	end
	return h("Frame", {
		BackgroundColor3 = Color3.fromRGB(245, 245, 245),
		BorderColor3 = Color3.fromRGB(0, 0, 0),
		BorderSizePixel = 1,
		Position = UDim2.fromOffset((x - 1) * (view.CELL_SIZE + view.CELL_GAP), (y - 1) * (view.CELL_SIZE + view.CELL_GAP)),
		Size = UDim2.fromOffset(view.GridPixelSize(width), view.GridPixelSize(height)),
		ZIndex = 20 + order,
		InputBegan = function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 then
				view.StartDrag(item.gun_id, true, input, x, y)
			end
		end,
	}, {
		h("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingLeft = UDim.new(0, 5), PaddingRight = UDim.new(0, 5) }),
		h("TextLabel", { BackgroundTransparency = 1, Font = Enum.Font.GothamBold, Text = weapon.display_name, TextColor3 = Color3.fromRGB(0, 0, 0), TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, TextWrapped = true, Size = UDim2.new(1, 0, 1, -22), ZIndex = 21 + order }),
		h("Frame", { BackgroundTransparency = 1, Position = UDim2.new(0, 4, 1, -22), Size = UDim2.new(1, -8, 0, 18), ZIndex = 22 + order }, slot_buttons),
	})
end

local function backpack_grid(view)
	local children = {}
	for row = 1, view.GRID_ROWS do
		for col = 1, view.GRID_COLUMNS do
			table.insert(children, h("Frame", { BackgroundColor3 = Color3.fromRGB(0, 0, 0), BorderColor3 = Color3.fromRGB(75, 75, 75), BorderSizePixel = 1, Position = UDim2.fromOffset((col - 1) * (view.CELL_SIZE + view.CELL_GAP), (row - 1) * (view.CELL_SIZE + view.CELL_GAP)), Size = UDim2.fromOffset(view.CELL_SIZE, view.CELL_SIZE) }))
		end
	end
	for index, item in view.shop_state.backpack or {} do
		table.insert(children, backpack_item(view, item, index))
	end
	return h("Frame", { Name = "BackpackGrid", BackgroundColor3 = Color3.fromRGB(0, 0, 0), BorderColor3 = Color3.fromRGB(245, 245, 245), BorderSizePixel = 1, Size = UDim2.fromOffset(view.GridPixelSize(view.GRID_COLUMNS), view.GridPixelSize(view.GRID_ROWS)), ClipsDescendants = true, LayoutOrder = 20 }, children)
end

function UiShopInventory.ShopView(view: View)
	if not view.shop_state then
		return nil
	end
	local remaining = (view.shop_state.rotation_ends_at or os.time()) - view.ServerNow()
	local shop_list = { h("UIPadding", { PaddingTop = UDim.new(0, 2) }), h("UIListLayout", { FillDirection = Enum.FillDirection.Vertical, Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }), label("Shop", 28, Color3.fromRGB(245, 245, 245), true), label("Rotation " .. view.FormatTime(remaining), 12, Color3.fromRGB(190, 190, 190), false) }
	for index, gun_id in view.shop_state.shop or {} do
		table.insert(shop_list, shop_card(view, gun_id, index + 10))
	end
	return panel({ Name = "ShopMenuView", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 0.08 }, {
		h("UIPadding", { PaddingTop = UDim.new(0, 18), PaddingBottom = UDim.new(0, 18), PaddingLeft = UDim.new(0, 18), PaddingRight = UDim.new(0, 18) }),
		panel({ Size = UDim2.new(0, 720, 1, 0), BackgroundTransparency = 1 }, shop_list),
	})
end

function UiShopInventory.InventoryView(view: View)
	if not view.shop_state then
		return nil
	end
	local stash_list = { h("UIPadding", { PaddingTop = UDim.new(0, 2) }), h("UIListLayout", { FillDirection = Enum.FillDirection.Vertical, Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }), label("Inventory", 28, Color3.fromRGB(245, 245, 245), true), label("Drag guns into backpack", 12, Color3.fromRGB(190, 190, 190), false) }
	for index, gun_id in view.shop_state.inventory or {} do
		table.insert(stash_list, stash_cell(view, gun_id, index + 10))
	end
	local backpack_list = { h("UIPadding", { PaddingTop = UDim.new(0, 2) }), h("UIListLayout", { FillDirection = Enum.FillDirection.Vertical, HorizontalAlignment = Enum.HorizontalAlignment.Center, Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }), label("Backpack 7x7", 28, Color3.fromRGB(245, 245, 245), true), label(view.status_message, 12, Color3.fromRGB(210, 210, 210), false), backpack_grid(view) }
	return h("Frame", { Name = "InventoryMenuView", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, {
		h("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 14), SortOrder = Enum.SortOrder.LayoutOrder }),
		panel({ Size = UDim2.new(0, 506, 1, 0), BackgroundTransparency = 0.08, LayoutOrder = 1 }, backpack_list),
		panel({ Size = UDim2.new(1, -520, 1, 0), BackgroundTransparency = 0.08, LayoutOrder = 2 }, stash_list),
	})
end

return UiShopInventory
