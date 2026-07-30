local StateStore = {}
StateStore.__index = StateStore

function StateStore.new(initial_values: { [string]: any }?, declared_keys: { string }?)
	local declared = {}
	for _, key in declared_keys or {} do
		assert(type(key) == "string" and key ~= "", "state keys must be non-empty strings")
		declared[key] = true
	end
	for key in initial_values or {} do
		declared[key] = true
	end
	return setmetatable({
		values = table.clone(initial_values or {}),
		declared = declared,
		listeners = {},
		version = 0,
	}, StateStore)
end

function StateStore:has(key: string): boolean
	return self.declared[key] == true
end

function StateStore:get(key: string)
	assert(self:has(key), string.format("undeclared state key %s", key))
	return self.values[key]
end

function StateStore:set(key: string, value: any)
	assert(self:has(key), string.format("undeclared state key %s", key))
	local previous = self.values[key]
	if previous == value then
		return false
	end
	self.values[key] = value
	self.version += 1
	local listeners = self.listeners[key]
	if listeners then
		for callback in listeners do
			callback(value, previous, self.version)
		end
	end
	return true
end

function StateStore:update(key: string, transform: (any) -> any)
	return self:set(key, transform(self:get(key)))
end

function StateStore:subscribe(key: string, callback: (any, any, number) -> ())
	assert(self:has(key), string.format("undeclared state key %s", key))
	assert(type(callback) == "function", "listener must be a function")
	local listeners = self.listeners[key]
	if not listeners then
		listeners = {}
		self.listeners[key] = listeners
	end
	listeners[callback] = true
	local connected = true
	return function()
		if connected then
			connected = false
			listeners[callback] = nil
		end
	end
end

function StateStore:snapshot()
	return table.clone(self.values)
end

function StateStore.bind_facade(store, facade: { [any]: any })
	return setmetatable(facade, {
		__index = function(_, key)
			if type(key) == "string" and store:has(key) then
				return store:get(key)
			end
			return nil
		end,
		__newindex = function(target, key, value)
			if type(key) == "string" and store:has(key) then
				store:set(key, value)
			else
				rawset(target, key, value)
			end
		end,
	})
end

return StateStore
