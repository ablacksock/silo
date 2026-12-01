--!strict
local backend = require("../backend")
local snapshot = require("../snapshot")
local types = require("../types")
local finite = require("../util/numeric")
local validate_member = require("../util/member")
local validate_range = require("../util/range")

type MemoryBackend = backend.RecordBackend
	& backend.MapBackend
	& backend.CounterBackend
	& backend.SetBackend
	& backend.OrderedBackend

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

local function set_at(self: Memory, key: string): { [types.Member]: boolean }?
	local stored = self._storage[key]
	assert(stored == nil or type(stored) == "table", "invalid stored set")
	return stored :: { [types.Member]: boolean }?
end

function namespace.add(self: Memory, key: string, amount: number): number
	check_mutation(self)
	local stored = self._storage[key]
	local count = if stored == nil then 0 else finite(stored, "stored count")
	local result = finite(count + finite(amount, "counter amount"), "counter result")
	self._storage[key] = result
	return result
end

function namespace.insert(self: Memory, key: string, member: types.Member): boolean
	check_mutation(self)
	validate_member(member)
	local members = set_at(self, key)
	if members == nil then
		self._storage[key] = { [member] = true }
		return true
	end
	if members[member] then
		return false
	end
	members[member] = true
	return true
end

function namespace.remove(self: Memory, key: string, member: types.Member): boolean
	check_mutation(self)
	validate_member(member)
	local members = set_at(self, key)
	if members == nil or not members[member] then
		return false
	end
	members[member] = nil
	return true
end

function namespace.has(self: Memory, key: string, member: types.Member): boolean
	validate_member(member)
	local members = set_at(self, key)
	return members ~= nil and members[member] == true
end

function namespace.members(self: Memory, key: string): { types.Member }
	local result = {}
	for member in set_at(self, key) or {} do
		table.insert(result, member)
	end
	return result
end

function namespace.size(self: Memory, key: string?): number
	local size = 0
	if key == nil then
		for _ in self._storage do
			size += 1
		end
	else
		for _ in set_at(self, key) or {} do
			size += 1
		end
	end
	return size
end

function namespace.range(self: Memory, options: types.RangeOptions?): ({ string }, types.Scores)
	validate_range(options)
	local bounds: types.RangeOptions = options or {}
	local keys: { string } = {}
	local scores: types.Scores = {}
	if bounds.limit == 0 then
		return keys, scores
	end

	for key, raw in self._storage do
		local score = finite(raw, "ordered score")
		if (bounds.min == nil or score >= bounds.min) and (bounds.max == nil or score <= bounds.max) then
			table.insert(keys, key)
			scores[key] = score
		end
	end

	table.sort(keys, function(left, right)
		local a, b = scores[left], scores[right]
		if a == b then
			return left < right
		end
		if bounds.descending then
			return a > b
		end
		return a < b
	end)

	if bounds.limit ~= nil then
		for index = #keys, bounds.limit + 1, -1 do
			scores[keys[index]] = nil
			keys[index] = nil
		end
	end
	return keys, scores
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

	self.add = namespace.add
	self.insert = namespace.insert
	self.remove = namespace.remove
	self.has = namespace.has
	self.members = namespace.members
	self.range = namespace.range
	return self :: MemoryBackend
end
