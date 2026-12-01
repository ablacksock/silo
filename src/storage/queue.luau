--!strict
local backend = require("../backend")
local types = require("../types")

local key = "__silo_queue"
local methods = {}

function methods.push<T>(self: types.Queue<T>, value: T)
	assert(value ~= nil, "queue value cannot be nil")
	self._handle:push(key, value)
end

function methods.pop<T>(self: types.Queue<T>): T?
	return self._handle:pop(key) :: T?
end

function methods.peek<T>(self: types.Queue<T>): T?
	return self._handle:peek(key) :: T?
end

function methods.size<T>(self: types.Queue<T>): number
	return self._handle:size(key)
end

function methods.erase<T>(self: types.Queue<T>): boolean
	return self._handle:erase(key)
end

return function<T>(handle: types.QueueBackend): types.Queue<T>
	backend.validate(handle :: backend.Handle)
	backend.require_operation(handle.unsupported, "push", handle.push, "queue")
	backend.require_operation(handle.unsupported, "pop", handle.pop, "queue")
	backend.require_operation(handle.unsupported, "peek", handle.peek, "queue")
	backend.require_operation(handle.unsupported, "size", handle.size, "queue")
	backend.require_operation(handle.unsupported, "erase", handle.erase, "queue")

	local self = {
		_handle = handle,
	}

	self.push = methods.push
	self.pop = methods.pop
	self.peek = methods.peek

	self.size = methods.size
	self.erase = methods.erase

	return self
end
