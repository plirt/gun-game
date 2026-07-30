
local RingBuffer = {}
RingBuffer.__index = RingBuffer

export type RingBuffer<T> = typeof(setmetatable({} :: {
	capacity: number,
	storage: { T? },
	count: number,
	write_index: number,
}, RingBuffer))

function RingBuffer.new<T>(capacity: number): RingBuffer<T>
	assert(type(capacity) == "number" and capacity >= 1 and capacity % 1 == 0, "capacity must be a positive integer")
	return setmetatable({
		capacity = capacity,
		storage = table.create(capacity),
		count = 0,
		write_index = 0,
	}, RingBuffer)
end

function RingBuffer:push<T>(value: T): T?
	self.write_index = self.write_index % self.capacity + 1
	local evicted = self.count == self.capacity and self.storage[self.write_index] or nil
	self.storage[self.write_index] = value
	self.count = math.min(self.count + 1, self.capacity)
	return evicted
end

function RingBuffer:size(): number
	return self.count
end

function RingBuffer:is_empty(): boolean
	return self.count == 0
end

function RingBuffer:get(logical_index: number)
	if logical_index < 1 or logical_index > self.count then
		return nil
	end
	local oldest_index = (self.write_index - self.count) % self.capacity + 1
	local physical_index = (oldest_index + logical_index - 2) % self.capacity + 1
	return self.storage[physical_index]
end

function RingBuffer:first()
	return self:get(1)
end

function RingBuffer:last()
	return self:get(self.count)
end

function RingBuffer:values<T>(): { T }
	local ordered = table.create(self.count)
	for index = 1, self.count do
		ordered[index] = self:get(index)
	end
	return ordered
end

function RingBuffer:for_each(callback: (any, number) -> ())
	for index = 1, self.count do
		callback(self:get(index), index)
	end
end

function RingBuffer:clear()
	table.clear(self.storage)
	self.count = 0
	self.write_index = 0
end

return RingBuffer
