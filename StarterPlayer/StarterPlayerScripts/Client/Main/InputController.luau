local InputController = {}
InputController.__index = InputController

export type ActionBinding = {
	key_codes: { Enum.KeyCode },
	context: string,
}

export type ActionHandler = {
	Pressed: (() -> ())?,
	Released: (() -> ())?,
}

local ACTION_CONTEXT_NAME = "GameplayInputActions"

local function create_context(): InputContext
	local existing = script:FindFirstChild(ACTION_CONTEXT_NAME)
	if existing then
		existing:Destroy()
	end
	local context = Instance.new("InputContext")
	context.Name = ACTION_CONTEXT_NAME
	context.Enabled = true
	context.Sink = false
	context.Priority = 100
	context.Parent = script
	return context
end

local function create_action(controller, action_name: string, binding: ActionBinding, handler: ActionHandler): InputAction
	local action = Instance.new("InputAction")
	action.Name = action_name
	action.Type = Enum.InputActionType.Bool
	for _, key_code in binding.key_codes do
		local input_binding = Instance.new("InputBinding")
		input_binding.KeyCode = key_code
		input_binding.Parent = action
	end
	if handler.Pressed then
		action.Pressed:Connect(function()
			if controller.user_input_service:GetFocusedTextBox() or not controller.is_context_active(binding.context) then
				return
			end
			handler.Pressed()
		end)
	end
	if handler.Released then
		action.Released:Connect(handler.Released)
	end
	action.Parent = controller.context
	return action
end

function InputController.New(user_input_service: UserInputService, bindings: { [string]: ActionBinding }, handlers: { [string]: ActionHandler }, is_context_active: (string) -> boolean)
	local self = setmetatable({
		user_input_service = user_input_service,
		bindings = table.clone(bindings),
		handlers = handlers,
		is_context_active = is_context_active,
		context = create_context(),
		actions = {},
	}, InputController)
	for action_name, binding in self.bindings do
		local handler = handlers[action_name]
		if handler then
			self.actions[action_name] = create_action(self, action_name, binding, handler)
		end
	end
	return self
end

function InputController:Rebind(action_name: string, key_codes: { Enum.KeyCode }): boolean
	local binding = self.bindings[action_name]
	local handler = self.handlers[action_name]
	if not binding or not handler or #key_codes == 0 then
		return false
	end
	local existing = self.actions[action_name]
	if existing then
		existing:Destroy()
	end
	binding = {
		key_codes = table.clone(key_codes),
		context = binding.context,
	}
	self.bindings[action_name] = binding
	self.actions[action_name] = create_action(self, action_name, binding, handler)
	return true
end

function InputController:Destroy()
	self.context:Destroy()
	table.clear(self.actions)
end

return InputController
