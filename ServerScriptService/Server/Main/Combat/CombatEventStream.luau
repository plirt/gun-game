local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RingBuffer = require(ReplicatedStorage.Modules.Shared.Framework.RingBuffer)

local CombatEventStream = {}
CombatEventStream.__index = CombatEventStream

function CombatEventStream.New(capacity)
	return setmetatable({
		sequence = 0,
		listeners = {},
		all_listeners = {},
		history = RingBuffer.New(capacity or 1024),
	}, CombatEventStream)
end

local function make_connection(bucket, callback)
	local connected = true
	return {
		Disconnect = function()
			if not connected then
				return
			end
			connected = false
			bucket[callback] = nil
		end,
	}
end

function CombatEventStream:Subscribe(event_name, callback)
	assert(type(event_name) == "string" and event_name ~= "", "event_name is required")
	assert(type(callback) == "function", "callback is required")
	local bucket = self.listeners[event_name]
	if not bucket then
		bucket = {}
		self.listeners[event_name] = bucket
	end
	bucket[callback] = true
	return make_connection(bucket, callback)
end

function CombatEventStream:SubscribeAll(callback)
	assert(type(callback) == "function", "callback is required")
	self.all_listeners[callback] = true
	return make_connection(self.all_listeners, callback)
end

local function dispatch(bucket, event)
	if not bucket then
		return
	end
	local callbacks = {}
	for callback in bucket do
		table.insert(callbacks, callback)
	end
	for _, callback in callbacks do
		local ok, err = pcall(callback, event)
		if not ok then
			warn(err)
		end
	end
end

function CombatEventStream:Emit(event_name, payload)
	self.sequence += 1
	local event = table.clone(payload or {})
	event.type = event_name
	event.sequence = self.sequence
	event.time = event.time or workspace:GetServerTimeNow()
	table.freeze(event)
	self.history:Push(event)
	dispatch(self.listeners[event_name], event)
	dispatch(self.all_listeners, event)
	return event
end

function CombatEventStream:GetSince(oldest_time, predicate)
	local events = {}
	for _, event in self.history:Values() do
		if event.time >= oldest_time and (not predicate or predicate(event)) then
			table.insert(events, event)
		end
	end
	return events
end

function CombatEventStream:Clear()
	self.history:Clear()
end

return CombatEventStream
