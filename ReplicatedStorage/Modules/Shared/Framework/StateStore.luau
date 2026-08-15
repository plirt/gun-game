local StateStore = {}
StateStore.__index = StateStore

function StateStore.New(initial_values: { [string]: any }?, declared_keys: { string }?)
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

function StateStore:Has(key: string): boolean
	return self.declared[key] == true
end

function StateStore:Get(key: string)
	assert(self:Has(key), string.format("undeclared state key %s", key))
	return self.values[key]
end

function StateStore:Set(key: string, value: any)
	assert(self:Has(key), string.format("undeclared state key %s", key))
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

function StateStore:Update(key: string, transform: (any) -> any)
	return self:Set(key, transform(self:Get(key)))
end

function StateStore:Subscribe(key: string, callback: (any, any, number) -> ())
	assert(self:Has(key), string.format("undeclared state key %s", key))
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

function StateStore:Snapshot()
	return table.clone(self.values)
end

function StateStore.BindFacade(store, facade: { [any]: any })
	return setmetatable(facade, {
		__index = function(_, key)
			if type(key) == "string" and store:Has(key) then
				return store:Get(key)
			end
			return nil
		end,
		__newindex = function(target, key, value)
			if type(key) == "string" and store:Has(key) then
				store:Set(key, value)
			else
				rawset(target, key, value)
			end
		end,
	})
end

function StateStore.BindScope(store, facade: { [any]: any }, scope_name: string, allowed_keys: { string })
	local allowed = {}
	for _, key in allowed_keys do
		assert(type(key) == "string" and key ~= "", "scope keys must be non-empty strings")
		allowed[key] = true
	end
	table.freeze(allowed)

	return setmetatable({}, {
		__index = function(_, key)
			assert(allowed[key] == true, string.format("%s cannot read undeclared capability %s", scope_name, tostring(key)))
			if store:Has(key) then
				return store:Get(key)
			end
			return facade[key]
		end,
		__newindex = function(_, key, value)
			assert(allowed[key] == true, string.format("%s cannot write undeclared capability %s", scope_name, tostring(key)))
			if store:Has(key) then
				store:Set(key, value)
			else
				facade[key] = value
			end
		end,
		__metatable = "locked capability scope",
	})
end

return StateStore
