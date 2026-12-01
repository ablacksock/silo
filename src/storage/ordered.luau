--!strict
local backend = require("../backend")
local types = require("../types")
local finite = require("../util/numeric")
local validate_range = require("../util/range")

local function read(raw: unknown): number?
	if raw == nil then
		return nil
	end
	return finite(raw, "ordered score")
end

local function refresh(self: types.Ordered, key: string)
	self._cache[key] = read(self._handle:get(key))
end

local function commit(self: types.Ordered, key: string, transform: backend.Transform): boolean
	local committed = self._handle:update(key, transform)
	if committed == nil then
		return false
	end

	self._cache[key] = finite(committed, "ordered score")
	return true
end

local methods = {}

function methods.update(self: types.Ordered, key: string, transform: types.Transform<number?>): boolean
	return commit(self, key, function(raw)
		return read(transform(read(raw)))
	end)
end

function methods.replace(self: types.Ordered, key: string, score: number): boolean
	local value = finite(score, "ordered score")
	return commit(self, key, function()
		return value
	end)
end

function methods.erase(self: types.Ordered, key: string): boolean
	local erased = self._handle:erase(key)
	self._cache[key] = nil
	return erased
end

function methods.range(self: types.Ordered, options: types.RangeOptions?): ({ string }, types.Scores)
	local handle = self._handle
	local range = backend.require_operation(handle.unsupported, "range", handle.range, "ordered")
	validate_range(options)
	return range(handle, options)
end

function methods.size(self: types.Ordered): number
	local handle = self._handle
	local size = backend.require_operation(handle.unsupported, "size", handle.size, "ordered")
	return size(handle)
end

function methods.view(self: types.Ordered, key: string): types.View<number?>
	return {
		get = function()
			if self._cache[key] == nil then
				refresh(self, key)
			end
			return self._cache[key]
		end,
		refresh = function()
			refresh(self, key)
		end,
	}
end

return function(handle: backend.OrderedBackend): types.Ordered
	backend.validate_keyed(handle, "ordered")

	local self = {
		_handle = handle,
		_cache = {} :: types.Scores,
	}

	self.update = methods.update
	self.replace = methods.replace

	self.erase = methods.erase

	self.range = methods.range
	self.size = methods.size

	self.view = methods.view

	return self
end
