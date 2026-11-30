--!strict
local backend = require("../backend")
local snapshot = require("../snapshot")

type MemoryBackend = backend.RecordBackend & backend.MapBackend

type Memory = MemoryBackend & {
	_storage: { [string]: unknown },
	_transforming: boolean,
}

local function check_mutation(self: Memory)
	assert(not self._transforming, "reentrant memory backend mutation")
end

local function run_transform<T, R>(self: Memory, transform: (T) -> R, before: T): R
	local thread = coroutine.create(transform)
	self._transforming = true
	local ok, result = coroutine.resume(thread, before)
	self._transforming = false

	if coroutine.status(thread) ~= "dead" then
		coroutine.close(thread)
		error("memory backend transforms must not yield", 2)
	end
	if not ok then
		error(result, 2)
	end
	return result
end

local namespace = {}

function namespace.get(self: Memory, key: string): unknown
	return snapshot.copy(self._storage[key])
end

function namespace.update(self: Memory, key: string, transform: backend.Transform): unknown
	check_mutation(self)
	local result = run_transform(self, transform, snapshot.copy(self._storage[key]))
	if result == nil then
		return nil
	end

	local stored = snapshot.copy(result)
	local returned = snapshot.copy(stored)
	self._storage[key] = stored
	return returned
end

function namespace.erase(self: Memory, key: string): boolean
	check_mutation(self)
	local existed = self._storage[key] ~= nil
	self._storage[key] = nil
	return existed
end

function namespace.tx(self: Memory, keys: { string }, transform: backend.Transaction): { unknown }?
	check_mutation(self)
	local ordered_keys = table.clone(keys)
	backend.validate_keys(ordered_keys)

	local before: { unknown } = {}
	for index, key in ordered_keys do
		before[index] = snapshot.copy(self._storage[key])
	end

	local values = run_transform(self, transform, before)
	if values == nil or rawlen(values) ~= #ordered_keys then
		return nil
	end

	local staged: { unknown } = {}
	for index in ordered_keys do
		local value = rawget(values, index)
		if value == nil then
			return nil
		end
		staged[index] = snapshot.copy(value)
	end

	local returned = snapshot.copy(staged)
	for index, key in ordered_keys do
		self._storage[key] = staged[index]
	end
	return returned
end

function namespace.keys(self: Memory): { string }
	local keys = {}
	for key in self._storage do
		table.insert(keys, key)
	end
	return keys
end

function namespace.size(self: Memory): number
	local size = 0
	for _ in self._storage do
		size += 1
	end
	return size
end

return function(): MemoryBackend
	local self = {
		unsupported = {},
		_storage = {},
		_transforming = false,
	}

	self.get = namespace.get
	self.update = namespace.update
	self.erase = namespace.erase
	self.tx = namespace.tx
	self.keys = namespace.keys
	self.size = namespace.size
	return self :: MemoryBackend
end
