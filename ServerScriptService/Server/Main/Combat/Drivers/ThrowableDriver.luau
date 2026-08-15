local ThrowableDriver = {}
ThrowableDriver.__index = ThrowableDriver

function ThrowableDriver.New(event_stream)
	return setmetatable({
		event_stream = event_stream,
	}, ThrowableDriver)
end

function ThrowableDriver:Validate(actor, action)
	if type(action.execute) ~= "function" or typeof(action.direction) ~= "Vector3" then
		return false, "bad_throwable_action"
	end
	if action.direction.Magnitude <= 0 then
		return false, "bad_direction"
	end
	action.direction = action.direction.Unit
	return true, action
end

function ThrowableDriver:Activate(actor, action)
	local entity = actor:GetEntity()
	self.event_stream:Emit("throwable_activated", {
		actor = entity,
		item_id = action.item_id,
		direction = action.direction,
	})
	local ok, result = action.execute(actor, action, self.event_stream)
	if not ok then
		return false, result
	end
	return true, result
end

return ThrowableDriver
