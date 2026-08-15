local WeaponDriverRegistry = {}
WeaponDriverRegistry.__index = WeaponDriverRegistry

function WeaponDriverRegistry.New()
	return setmetatable({
		drivers = {},
	}, WeaponDriverRegistry)
end

function WeaponDriverRegistry:Register(driver_id, driver)
	assert(type(driver_id) == "string" and driver_id ~= "", "driver_id is required")
	assert(type(driver) == "table", "driver is required")
	assert(type(driver.Validate) == "function", "driver.Validate is required")
	assert(type(driver.Activate) == "function", "driver.Activate is required")
	assert(not self.drivers[driver_id], string.format("driver %s is already registered", driver_id))
	self.drivers[driver_id] = driver
	return driver
end

function WeaponDriverRegistry:Replace(driver_id, driver)
	assert(type(driver_id) == "string" and driver_id ~= "", "driver_id is required")
	assert(type(driver) == "table", "driver is required")
	assert(type(driver.Validate) == "function", "driver.Validate is required")
	assert(type(driver.Activate) == "function", "driver.Activate is required")
	self.drivers[driver_id] = driver
	return driver
end

function WeaponDriverRegistry:Get(driver_id)
	return self.drivers[driver_id]
end

function WeaponDriverRegistry:GetIds()
	local ids = {}
	for driver_id in self.drivers do
		table.insert(ids, driver_id)
	end
	table.sort(ids)
	return ids
end

return WeaponDriverRegistry
