local ServerStorage = game:GetService("ServerStorage")

local function format_value(value)
	if type(value) == "string" then
		return string.format("%q", value)
	end
	return tostring(value)
end

local expect = {}

function expect.Equal(actual, expected)
	if actual ~= expected then
		error(string.format("expected %s, got %s", format_value(expected), format_value(actual)), 2)
	end
end

function expect.Truthy(value)
	if not value then
		error(string.format("expected truthy, got %s", format_value(value)), 2)
	end
end

function expect.Falsy(value)
	if value then
		error(string.format("expected falsy, got %s", format_value(value)), 2)
	end
end

function expect.Throws(callback)
	local ok, message = pcall(callback)
	if ok then
		error("expected the function to throw", 2)
	end
	return tostring(message)
end

local function run_one(callback, timeout)
	local done = false
	local ok = false
	local failure
	local started_at = os.clock()
	task.spawn(function()
		ok, failure = pcall(callback)
		done = true
	end)
	while not done and os.clock() - started_at < timeout do
		task.wait()
	end
	if not done then
		return false, string.format("exceeded %.1fs", timeout)
	end
	return ok, failure
end

return function(filter: string?, timeout: number?)
	timeout = timeout or 5
	local totals = { run = 0, passed = 0, failed = 0 }
	for _, case_module in ServerStorage.UnitTest.Cases:GetChildren() do
		if not case_module:IsA("ModuleScript") or filter and not string.find(case_module.Name, filter, 1, true) then
			continue
		end
		local loaded, register_cases = pcall(require, case_module)
		if not loaded or type(register_cases) ~= "function" then
			totals.run += 1
			totals.failed += 1
			warn(string.format("[FAIL] %s could not load: %s", case_module.Name, tostring(register_cases)))
			continue
		end
		local test_context = { expect = expect }
		function test_context.Test(name, callback)
			totals.run += 1
			local passed, failure = run_one(callback, timeout :: number)
			if passed then
				totals.passed += 1
				print(string.format("[PASS] %s > %s", case_module.Name, name))
			else
				totals.failed += 1
				warn(string.format("[FAIL] %s > %s | %s", case_module.Name, name, tostring(failure)))
			end
		end
		local registered, failure = pcall(register_cases, test_context)
		if not registered then
			totals.run += 1
			totals.failed += 1
			warn(string.format("[FAIL] %s could not register: %s", case_module.Name, tostring(failure)))
		end
	end
	print(string.format("[SUMMARY] %d run, %d passed, %d failed", totals.run, totals.passed, totals.failed))
	return totals
end
