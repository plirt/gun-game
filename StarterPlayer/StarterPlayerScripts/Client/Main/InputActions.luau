local InputActions = {}
InputActions.__index = InputActions

export type InputAction = "Reload" | "CommandTarget" | "Fire" | "Aim"
export type InputPhase = "Pressed" | "Released"
export type WeaponInputConsumer = {
	CanAcceptInput: (WeaponInputConsumer) -> boolean,
	Reload: (WeaponInputConsumer) -> boolean,
	CommandTarget: (WeaponInputConsumer) -> boolean,
	BeginFire: (WeaponInputConsumer) -> boolean,
	EndFire: (WeaponInputConsumer) -> (),
	BeginAim: (WeaponInputConsumer) -> boolean,
	EndAim: (WeaponInputConsumer) -> (),
}

function InputActions.New(
	get_consumer: () -> WeaponInputConsumer?,
	can_accept_input: () -> boolean
)
	assert(type(get_consumer) == "function", "InputActions needs a weapon consumer provider")
	assert(type(can_accept_input) == "function", "InputActions needs an input-context policy")
	return setmetatable({
		get_consumer = get_consumer,
		can_accept_input = can_accept_input,
	}, InputActions)
end

function InputActions:Dispatch(action: InputAction, phase: InputPhase): boolean
	local consumer = self.get_consumer()
	if phase == "Released" then
		if action == "Fire" then
			if consumer then
				consumer:EndFire()
			end
			return consumer ~= nil
		elseif action == "Aim" then
			if consumer then
				consumer:EndAim()
			end
			return consumer ~= nil
		end
		return false
	end

	if phase ~= "Pressed"
		or not self.can_accept_input()
		or not consumer
		or not consumer:CanAcceptInput()
	then
		return false
	end

	if action == "Reload" then
		return consumer:Reload()
	elseif action == "CommandTarget" then
		return consumer:CommandTarget()
	elseif action == "Fire" then
		return consumer:BeginFire()
	elseif action == "Aim" then
		return consumer:BeginAim()
	end
	return false
end

return InputActions
